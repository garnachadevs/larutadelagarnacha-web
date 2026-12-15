'use client';

import {
  useCallback,
  useEffect,
  useRef,
  useState,
} from 'react';

import { useRouter } from 'next/navigation';
import { useTranslations } from 'next-intl';
import { Camera, ImagePlus, ScanLine, Volume2, VolumeX, CheckCircle2, AlertTriangle, XCircle } from 'lucide-react';
import jsQR from 'jsqr';

interface Props {
  sessionId: string;
}

const resultCodes = new Set<string>([
  'acceso_autorizado',
  'ya_utilizado',
  'codigo_invalido',
  'fuera_de_horario',
  'sin_autorizacion',
  'origen_no_permitido',
  'acceso_suspendido',
  'error_validacion',
  'error_camara',
  'sin_qr',
]);

// Audios locales, sin servicios ni dependencias externas.
const audioFiles = {
  preview: '/audio/tickets/preview.wav',
  granted: '/audio/tickets/granted.wav',
  rejected: '/audio/tickets/rejected.wav',
} as const;

function decode(
  source: CanvasImageSource,
  width: number,
  height: number
): string | null {
  if (!width || !height) return null;

  const scale = Math.min(1, 1000 / Math.max(width, height));

  const canvas = document.createElement('canvas');
  canvas.width = Math.max(1, Math.round(width * scale));
  canvas.height = Math.max(1, Math.round(height * scale));

  const context = canvas.getContext('2d', {
    willReadFrequently: true,
  });

  if (!context) return null;

  context.drawImage(
    source,
    0,
    0,
    canvas.width,
    canvas.height
  );

  const image = context.getImageData(
    0,
    0,
    canvas.width,
    canvas.height
  );

  const result = jsQR(
    image.data,
    image.width,
    image.height,
    { inversionAttempts: 'dontInvert' }
  );

  return result?.data ?? null;
}

export default function TicketScanner({
  sessionId,
}: Props) {
  const router = useRouter();
  const t = useTranslations('AccessControl.Scanner');

  const videoRef = useRef<HTMLVideoElement>(null);
  const busyRef = useRef(false);
  const audioRef = useRef<HTMLAudioElement>(null);
  const soundRef = useRef(false);
  const playbackId = useRef(0);
  const [soundEnabled, setSoundEnabled] = useState(false);
  const [soundUnavailable, setSoundUnavailable] = useState(false);

  useEffect(() => {
    const audio = audioRef.current;
    return () => {
      playbackId.current += 1;
      audio?.pause();
    };
  }, []);

  const playSound = useCallback((kind: keyof typeof audioFiles) => {
    if (!soundRef.current) return;
    const audio = audioRef.current;
    const id = ++playbackId.current;
    const current = () => audioRef.current === audio &&
      soundRef.current && playbackId.current === id;
    const failed = (error: unknown) => {
      if (!current()) return;
      setSoundUnavailable(true);
      // Solo el tipo de error; no registrar boletos ni datos privados.
      console.warn('[LRG_AUDIO]', error instanceof Error ? error.name : 'PlaybackError');
    };
    if (!audio) {
      failed(new Error('AudioUnavailable'));
      return;
    }
    try {
      const source = audioFiles[kind];
      audio.pause();
      audio.muted = false;
      if (audio.getAttribute('src') !== source) {
        audio.src = source;
      } else {
        audio.currentTime = 0;
      }
      // La llamada inicial se ejecuta directamente dentro del toque.
      void audio.play().then(() => {
        if (current()) setSoundUnavailable(false);
      }).catch(failed);
    } catch (error) {
      failed(error);
    }
  }, []);

  function toggleSound() {
    const enabled = !soundRef.current;
    soundRef.current = enabled;
    setSoundEnabled(enabled);
    setSoundUnavailable(false);
    if (enabled) {
      playSound('preview');
    } else {
      playbackId.current += 1;
      audioRef.current?.pause();
    }
  }

  const notify = useCallback((outcome: string) => {
    if (!soundRef.current) return;
    if (outcome === 'acceso_autorizado') {
      playSound('granted');
    } else if (['ya_utilizado', 'codigo_invalido', 'formato_invalido',
      'fuera_de_horario', 'sin_autorizacion', 'acceso_suspendido',
      'origen_no_permitido'].includes(outcome)) {
      playSound('rejected');
    }
  }, [playSound]);

  const [camera, setCamera] = useState(false);
  const [pending, setPending] = useState(false);
  const [reading, setReading] = useState(false);
  const [result, setResult] = useState<string | null>(null);

  const validate = useCallback(async (code: string) => {
    if (busyRef.current) return;

    if (!/^[0-9a-f]{64}$/.test(code)) {
      setResult('formato_invalido');
      notify('formato_invalido');
      return;
    }

    busyRef.current = true;
    setPending(true);
    setResult(null);

    try {
      const response = await fetch(
        '/api/tour-access/validate',
        {
          method: 'POST',
          credentials: 'same-origin',
          cache: 'no-store',
          headers: {
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ sessionId, code }),
          signal: AbortSignal.timeout(15000),
        }
      );

      const data = await response.json();

      const outcome =
        typeof data.resultado === 'string' &&
        resultCodes.has(data.resultado)
          ? data.resultado
          : 'error_validacion';

      setResult(outcome);
      notify(outcome);

      // Actualizar el contador desde el servidor.
      router.refresh();

    } catch {
      setResult('error_validacion');
    } finally {
      busyRef.current = false;
      setPending(false);
    }

  }, [sessionId, router, notify]);

  useEffect(() => {
    if (!camera) return;

    let disposed = false;
    let stream: MediaStream | null = null;
    let timer: number | undefined;

    function stopStream() {
      stream?.getTracks().forEach(track => track.stop());
    }

    async function start() {
      try {
        if (
          !window.isSecureContext ||
          !navigator.mediaDevices?.getUserMedia
        ) {
          throw new Error('CAMERA_UNAVAILABLE');
        }

        stream = await navigator.mediaDevices.getUserMedia({
          audio: false,
          video: {
            facingMode: { ideal: 'environment' },
            width: { ideal: 1280 },
            height: { ideal: 720 },
          },
        });

        if (disposed) {
          stopStream();
          return;
        }

        const video = videoRef.current;

        if (!video) {
          stopStream();
          return;
        }

        video.srcObject = stream;
        await video.play();

        if (disposed) {
          stopStream();
          return;
        }

        function scan() {
          if (disposed || !video) return;

          try {
            if (
              video.readyState >= 2 &&
              video.videoWidth &&
              video.videoHeight
            ) {
              const code = decode(
                video,
                video.videoWidth,
                video.videoHeight
              );

              if (code !== null) {
                stopStream();
                setCamera(false);
                void validate(code);
                return;
              }
            }

            // Limitar el procesamiento a 5 lecturas por segundo.
            timer = window.setTimeout(scan, 200);

          } catch {
            stopStream();
            setCamera(false);
            setResult('error_camara');
          }
        }

        scan();

      } catch {
        stopStream();

        if (!disposed) {
          setCamera(false);
          setResult('error_camara');
        }
      }
    }

    void start();

    return () => {
      disposed = true;

      if (timer !== undefined) {
        window.clearTimeout(timer);
      }

      stopStream();
    };

  }, [camera, validate]);

  async function readFile(file: File) {
    if (busyRef.current || reading || camera) return;

    setResult(null);
    setReading(true);

    try {
      if (
        !['image/png', 'image/jpeg', 'image/webp']
          .includes(file.type) ||
        file.size > 5 * 1024 * 1024
      ) {
        setResult('sin_qr');
        return;
      }

      const bitmap = await createImageBitmap(file);

      let code: string | null;

      try {
        code = decode(bitmap, bitmap.width, bitmap.height);
      } finally {
        bitmap.close();
      }

      if (code === null) {
        setResult('sin_qr');
        return;
      }

      await validate(code);

    } catch {
      setResult('sin_qr');
    } finally {
      setReading(false);
    }
  }

  const busy = pending || reading;

  return (
    <div className="space-y-4 rounded-2xl border border-zinc-200 p-4">
      <div className="flex items-center gap-2 font-bold text-zinc-900">
        <ScanLine className="h-5 w-5 text-orange-500" />
        {t('title')}
      </div>

      <audio ref={audioRef} src={audioFiles.preview} preload="auto" aria-hidden="true" />

      <button
        type="button"
        aria-pressed={soundEnabled}
        disabled={busy || camera}
        onClick={toggleSound}
        className="flex w-full items-center justify-center gap-2 rounded-xl border border-zinc-300 bg-white p-3 text-sm font-bold text-zinc-800 disabled:opacity-50"
      >
        {soundEnabled ? <Volume2 className="h-5 w-5" aria-hidden="true" /> : <VolumeX className="h-5 w-5" aria-hidden="true" />}
        {t('sound')}: {soundEnabled ? t('soundOn') : t('soundOff')}
      </button>
      {soundEnabled && soundUnavailable && (
        <p role="status" className="text-sm text-amber-800">{t('soundUnavailable')}</p>
      )}

      {camera && (
        <div className="relative overflow-hidden rounded-xl bg-black">
          <video
            ref={videoRef}
            autoPlay
            muted
            playsInline
            className="aspect-[4/3] w-full object-contain"
          />

          <div className="pointer-events-none absolute inset-[18%] rounded-xl border-2 border-orange-400" />
        </div>
      )}

      <button
        type="button"
        disabled={busy}
        onClick={() => {
          setResult(null);
          setCamera(value => !value);
        }}
        className="flex w-full items-center justify-center gap-2 rounded-xl bg-orange-500 px-4 py-4 font-bold text-white disabled:opacity-50"
      >
        <Camera className="h-5 w-5" />

        {camera
          ? t('stopCamera')
          : result === 'acceso_autorizado' || result === 'ya_utilizado'
            ? t('scanNext')
            : t('startCamera')}
      </button>

      <label
        className={`flex items-center justify-center gap-2 rounded-xl border border-zinc-300 bg-white p-3 text-sm font-semibold text-zinc-700 ${
          busy || camera
            ? 'cursor-not-allowed opacity-50'
            : 'cursor-pointer hover:bg-zinc-50'
        }`}
      >
        <ImagePlus className="h-5 w-5" />

        {t('selectImage')}

        <input
          type="file"
          accept="image/png,image/jpeg,image/webp"
          disabled={busy || camera}
          className="sr-only"
          onChange={event => {
            const file = event.target.files?.[0];
            event.target.value = '';

            if (file) void readFile(file);
          }}
        />
      </label>

      {busy && (
        <p role="status" className="text-center text-sm text-zinc-500">
          {t('verifying')}
        </p>
      )}

      {result && (
        <div
          role="status"
          aria-live="polite"
          className={`flex flex-col items-center gap-3 rounded-2xl border border-current p-5 text-center text-lg font-black ${
            result === 'acceso_autorizado'
              ? 'bg-green-100 text-green-900'
              : result === 'ya_utilizado' ||
                  result === 'fuera_de_horario'
                ? 'bg-amber-100 text-amber-900'
                : 'bg-red-100 text-red-900'
          }`}
        >
          {result === 'acceso_autorizado' ? (
            <CheckCircle2 className="h-12 w-12" aria-hidden="true" />
          ) : result === 'ya_utilizado' || result === 'fuera_de_horario' ? (
            <AlertTriangle className="h-12 w-12" aria-hidden="true" />
          ) : (
            <XCircle className="h-12 w-12" aria-hidden="true" />
          )}
          <span>{t(`results.${result}`)}</span>
          {result === 'error_validacion' && (
            <p className="text-sm font-medium">{t('verifyOutcome')}</p>
          )}
        </div>
      )}
    </div>
  );
}
