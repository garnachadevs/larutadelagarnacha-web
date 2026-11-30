import Image from 'next/image';
import Link from 'next/link';
import { redirect } from 'next/navigation';
import AuthForm from '@/components/auth/AuthForm';
import PasswordInput from '@/components/auth/PasswordInput';
import logo from '../../../../public/brand/lrg_2.png';
import { cookies } from 'next/headers';
import { ArrowLeft, ShieldCheck, MailCheck, RefreshCw } from 'lucide-react';
import { register, confirmRegistration, resendRegistrationCode } from '@/app/actions/registration';
import { createClient } from '@/utils/supabase/server';

interface Props {
  params: Promise<{ locale: string }>;
  searchParams: Promise<{ step?: string; error?: string; notice?: string }>;
}

const inputClass = 'w-full border border-zinc-300 rounded-xl px-4 py-3 text-zinc-900 outline-none focus:border-orange-500 focus:ring-2 focus:ring-orange-500/20';
const buttonClass = 'w-full bg-orange-500 hover:bg-orange-600 text-white font-bold py-4 rounded-xl shadow-lg shadow-orange-500/20 transition-colors';
const labelClass = 'block text-sm font-bold text-zinc-700 mb-2';

export default async function RegistrationPage({ params, searchParams }: Props) {
  const { locale } = await params;
  const { step, error, notice } = await searchParams;
  const isEn = locale === 'en';
  const isConfirm = step === 'confirm';
  const supabase = await createClient();
  const { data } = await supabase.auth.getUser();
  if (data.user) redirect(`/${locale}/mi-cuenta`);
  const cookieStore = await cookies();
  const pendingEmail = cookieStore.get('lrg_pending_email')?.value;
  if (isConfirm && !pendingEmail) redirect(`/${locale}/registro?error=expired`);
  let errorMessage = '';
  if (error === 'expired') errorMessage = isEn ? 'Your verification session has expired. Please start again.' : 'Tu sesión de verificación ha expirado. Inicia el proceso nuevamente.';
  else if (error === 'captcha') errorMessage = isEn ? 'Security verification failed. Please try again.' : 'No se pudo verificar la seguridad. Inténtalo nuevamente.';
  else if (error === 'validation') errorMessage = isEn ? 'Check your email and password requirements.' : 'Revisa tu correo y comprueba que las contraseñas coincidan y cumplan los requisitos.';
  else if (error === 'code') errorMessage = isEn ? 'The verification code is incorrect or expired.' : 'El código de verificación es incorrecto o ha expirado.';
  else if (error === 'resend') errorMessage = isEn ? 'Unable to resend the code. Wait a moment and try again.' : 'No fue posible reenviar el código. Espera un momento e inténtalo nuevamente.';
  else if (error) errorMessage = isEn ? 'Unable to complete the request. Try again later.' : 'No fue posible completar la solicitud. Inténtalo más tarde.';
  return (
    <main className="min-h-screen bg-neutral-50 pt-32 pb-20 px-4 sm:px-6">
      <div className="max-w-5xl mx-auto">
        <Link href={`/${locale}/login`} className="inline-flex items-center gap-2 text-sm font-semibold text-zinc-600 hover:text-orange-600 mb-6">
          <ArrowLeft className="w-4 h-4" /> {isEn ? 'Back to sign in' : 'Volver al inicio de sesión'}
        </Link>
        <div className="grid md:grid-cols-2 rounded-3xl overflow-hidden bg-white border border-zinc-200 shadow-xl">
          <div className="bg-zinc-950 text-white p-10 lg:p-14 flex flex-col justify-center">
            <Image src={logo} alt="La Ruta de la Garnacha" className="w-[180px] max-w-full h-auto object-contain mb-12" />
            <p className="text-orange-500 text-xs font-bold uppercase tracking-widest mb-4">{isEn ? 'Garnachero Community' : 'Comunidad Garnachera'}</p>
            <h1 className="text-4xl lg:text-5xl font-black tracking-tight leading-tight">{isEn ? 'Join the community.' : 'Únete a la comunidad.'}</h1>
            <p className="text-zinc-400 mt-6 leading-relaxed">{isEn ? 'Manage your purchases, tours and experiences from your own account.' : 'Administra tus compras, tours y experiencias desde tu propia cuenta.'}</p>
            <div className="flex items-center gap-2 text-zinc-400 text-xs mt-12">
              <ShieldCheck className="w-5 h-5 text-orange-500 shrink-0" /> {isEn ? 'Protected account access' : 'Acceso protegido a tu cuenta'}
            </div>
          </div>
          <div className="p-8 sm:p-12 flex flex-col justify-center">
            {isConfirm && <div className="w-14 h-14 rounded-2xl bg-orange-50 text-orange-500 flex items-center justify-center mb-6"><MailCheck className="w-7 h-7" /></div>}
            <h2 className="text-3xl font-black text-zinc-900 mb-2">{isConfirm ? (isEn ? 'Verify your email' : 'Verifica tu correo') : (isEn ? 'Create account' : 'Crear cuenta')}</h2>
            <p className="text-sm text-zinc-500 mb-8">{isConfirm ? (isEn ? 'Enter the 8-digit code sent to your email.' : 'Introduce el código de 8 dígitos que enviamos a tu correo.') : (isEn ? 'Create your garnachero account.' : 'Crea tu cuenta de garnachero.')}</p>
            {errorMessage && <div role="alert" className="mb-5 rounded-xl bg-red-50 border border-red-200 p-4 text-sm text-red-700">{errorMessage}</div>}
            {isConfirm && notice === 'resent' && !error && (
              <div role="status" className="mb-5 rounded-xl border border-green-200 bg-green-50 p-4 text-sm text-green-700">
                {isEn ? 'If the request is accepted, you will receive a new code.' : 'Si la solicitud es aceptada, recibirás un nuevo código.'}
              </div>
            )}
            <AuthForm action={isConfirm ? confirmRegistration : register} className="space-y-5" isEn={isEn} key={isConfirm ? "confirm" : "request"} requiresCaptcha={!isConfirm} buttonClass={buttonClass} submitContent={isConfirm ? (isEn ? 'Verify account' : 'Verificar cuenta') : (isEn ? 'Create account' : 'Crear cuenta')}>
              <input type="hidden" name="locale" value={locale} />
              {isConfirm ? (
                <>
                  <div className="bg-orange-50 border border-orange-100 rounded-xl p-4 text-center">
                    <p className="text-xs text-zinc-500 mb-2">{isEn ? 'Email address:' : 'Correo electrónico:'}</p>
                    <p className="text-sm font-bold text-zinc-900 break-all">{pendingEmail}</p>
                    <Link href={`/${locale}/registro`} className="inline-block mt-3 text-xs font-semibold text-orange-600 hover:underline">{isEn ? 'Change email address' : 'Cambiar correo electrónico'}</Link>
                  </div>
                  <p className="text-xs text-zinc-500 leading-relaxed">{isEn ? 'If the account is eligible and the request is accepted, you will receive a code.' : 'Si la cuenta es elegible y la solicitud es aceptada, recibirás un código.'}</p>
                  <div>
                    <label htmlFor="token" className={labelClass}>{isEn ? 'Verification code' : 'Código de verificación'}</label>
                    <input id="token" name="token" type="text" inputMode="numeric" autoComplete="one-time-code" minLength={8} maxLength={8} pattern="[0-9]{8}" placeholder="00000000" required className={`${inputClass} text-center text-2xl tracking-[0.25em] font-semibold`} />
                    <p className="text-xs text-zinc-500 mt-2 text-center">{isEn ? 'The code expires after 10 minutes.' : 'El código expira después de 10 minutos.'}</p>
                  </div>
                </>
              ) : (
                <>
              <div>
                <label htmlFor="email" className={labelClass}>{isEn ? 'Email address' : 'Correo electrónico'}</label>
                <input id="email" name="email" type="email" autoComplete="email" maxLength={254} required placeholder="correo@ejemplo.com" className={inputClass} />
              </div>
              <div>
                <label htmlFor="password" className={labelClass}>{isEn ? 'Password' : 'Contraseña'}</label>
                <PasswordInput isEn={isEn} id="password" name="password" autoComplete="new-password" minLength={12} maxLength={72} required className={inputClass} />
                <p className="text-xs text-zinc-500 mt-2">{isEn ? 'At least 12 characters, up to 72 UTF-8 bytes.' : 'Mínimo 12 caracteres, hasta 72 bytes en UTF-8.'}</p>
              </div>
              <div>
                <label htmlFor="confirmation" className={labelClass}>{isEn ? 'Confirm password' : 'Confirmar contraseña'}</label>
                <PasswordInput isEn={isEn} id="confirmation" name="confirmation" autoComplete="new-password" minLength={12} maxLength={72} required className={inputClass} />
              </div>
                </>
              )}
            </AuthForm>
            {isConfirm && (
              <div className="mt-6 pt-5 border-t border-zinc-200">
                <p className="text-sm text-zinc-500 text-center mb-3">{isEn ? 'Did not receive the code?' : '¿No recibiste el código?'}</p>
                <AuthForm action={resendRegistrationCode} className="space-y-3" isEn={isEn} buttonClass="w-full flex items-center justify-center gap-2 border border-orange-200 bg-orange-50 text-orange-600 hover:bg-orange-100 font-semibold py-3 rounded-xl transition-colors" submitContent={<><RefreshCw className="w-4 h-4" />{isEn ? 'Resend code' : 'Reenviar código'}</>}>
                  <input type="hidden" name="locale" value={locale} />
                </AuthForm>
                <p className="text-xs text-zinc-500 text-center mt-3">{isEn ? 'Check your spam folder and wait at least 60 seconds between requests.' : 'Revisa tu correo no deseado y espera al menos 60 segundos entre solicitudes.'}</p>
              </div>
            )}
            <div className="mt-8 pt-6 border-t border-zinc-200 text-center">
              <p className="text-sm text-zinc-500">{isEn ? 'Already have an account?' : '¿Ya tienes una cuenta?'}{' '}<Link href={`/${locale}/login`} className="font-bold text-orange-600 hover:text-orange-700">{isEn ? 'Sign in' : 'Iniciar sesión'}</Link></p>
            </div>
          </div>
        </div>
      </div>
    </main>
  );
}
