'use client';

import Script from 'next/script';
import { useLocale, useTranslations } from 'next-intl';
import { useEffect, useRef, useState, type ReactNode } from 'react';
import { useFormStatus } from 'react-dom';

type TurnstileApi = {
  render: (container: HTMLElement, options: {
    sitekey: string;
    language: string;
    size: 'flexible' | 'compact';
    theme: 'light';
    'response-field': false;
    'refresh-expired': 'auto';
    callback: (token: string) => void;
    'expired-callback': () => void;
    'error-callback': () => void;
    'timeout-callback': () => void;
  }) => string;
  reset: (id: string) => void;
  remove: (id: string) => void;
};

function getTurnstile() {
  return (window as Window & { turnstile?: TurnstileApi }).turnstile;
}

interface Props {
  action: (data: FormData) => Promise<void>;
  children: ReactNode;
  submitContent: ReactNode;
  buttonClass: string;
  requiresCaptcha?: boolean;
  className?: string;
}

function SubmitButton({ disabled, className, children }: {
  disabled: boolean; className: string; children: ReactNode;
}) {
  const t = useTranslations('Auth');
  const { pending } = useFormStatus();
  return (
    <button type="submit" disabled={disabled || pending}
      className={`${className} disabled:opacity-50 disabled:cursor-not-allowed`}>
      {pending ? (t('processing')) : children}
    </button>
  );
}

export default function AuthForm({ action, children, submitContent, buttonClass,
  requiresCaptcha = true, className = 'space-y-5' }: Props) {
  const t = useTranslations('Auth');
  const locale = useLocale();
  const isEn = locale === 'en';
  const siteKey = process.env.NEXT_PUBLIC_TURNSTILE_SITE_KEY;
  const container = useRef<HTMLDivElement>(null);
  const widget = useRef<string | null>(null);
  const [scriptReady, setScriptReady] = useState(false);
  const [token, setToken] = useState('');
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    if (!requiresCaptcha || !siteKey || !scriptReady || !container.current) return;
    const api = getTurnstile();
    if (!api) return;
    const id = api.render(container.current, {
      sitekey: siteKey,
      language: isEn ? 'en' : 'es',
      size: container.current.clientWidth < 300 ? 'compact' : 'flexible',
      theme: 'light',
      'response-field': false,
      'refresh-expired': 'auto',
      callback: (value) => { setToken(value); setFailed(false); },
      'expired-callback': () => setToken(''),
      'error-callback': () => { setToken(''); setFailed(true); },
      'timeout-callback': () => { setToken(''); setFailed(true); },
    });
    widget.current = id;
    return () => {
      api.remove(id);
      widget.current = null;
    };
  }, [requiresCaptcha, siteKey, scriptReady, isEn]);

  function resetCaptcha() {
    setToken('');
    setFailed(false);
    if (widget.current !== null) getTurnstile()?.reset(widget.current);
  }

  async function submit(data: FormData) {
    if (requiresCaptcha && !token) return;
    if (requiresCaptcha) data.set('captchaToken', token);
    try {
      await action(data);
    } finally {
      // Los tokens son de un solo uso. No reutilizar despues de un intento.
      if (requiresCaptcha) resetCaptcha();
    }
  }

  return (
    <form action={submit} className={className}>
      {children}
      {requiresCaptcha && (
        <div className="space-y-2">
          {siteKey ? (
            <>
              <Script src="https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit"
                strategy="afterInteractive" onReady={() => setScriptReady(true)}
                onError={() => { setToken(''); setFailed(true); }} />
              <div ref={container} className="w-full min-w-0" />
              {failed ? (
                <div role="alert" className="text-xs text-red-700">
                  {t('captcha.failed')}{' '}
                  <button type="button" className="font-semibold underline" onClick={() => {
                    if (widget.current !== null) resetCaptcha(); else window.location.reload();
                  }}>{t('retry')}</button>
                </div>
              ) : (
                <p aria-live="polite" className="text-xs text-zinc-500">
                  {token ? (t('captcha.complete')) :
                    (t('captcha.instructions'))}
                </p>
              )}
            </>
          ) : (
            <p role="alert" className="text-xs text-red-700">
              {t('captcha.unavailable')}
            </p>
          )}
        </div>
      )}
      <SubmitButton disabled={requiresCaptcha && !token} className={buttonClass}>
        {submitContent}
      </SubmitButton>
    </form>
  );
}
