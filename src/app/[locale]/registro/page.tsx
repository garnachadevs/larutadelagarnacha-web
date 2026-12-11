import { getTranslations } from 'next-intl/server';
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
  const t = await getTranslations({ locale, namespace: 'Auth' });
  const isConfirm = step === 'confirm';
  const supabase = await createClient();
  const { data } = await supabase.auth.getUser();
  if (data.user) redirect(`/${locale}/mi-cuenta`);
  const cookieStore = await cookies();
  const pendingEmail = cookieStore.get('lrg_pending_email')?.value;
  if (isConfirm && !pendingEmail) redirect(`/${locale}/registro?error=expired`);
  let errorMessage = '';
  if (error === 'expired') errorMessage = t('errors.expired');
  else if (error === 'captcha') errorMessage = t('errors.captcha');
  else if (error === 'validation') errorMessage = t('errors.registrationValidation');
  else if (error === 'code') errorMessage = t('errors.code');
  else if (error === 'resend') errorMessage = t('errors.resend');
  else if (error) errorMessage = t('errors.generic');
  return (
    <main className="min-h-screen bg-neutral-50 pt-32 pb-20 px-4 sm:px-6">
      <div className="max-w-5xl mx-auto">
        <Link href={`/${locale}/login`} className="inline-flex items-center gap-2 text-sm font-semibold text-zinc-600 hover:text-orange-600 mb-6">
          <ArrowLeft className="w-4 h-4" /> {t('backSignIn')}
        </Link>
        <div className="grid md:grid-cols-2 rounded-3xl overflow-hidden bg-white border border-zinc-200 shadow-xl">
          <div className="bg-zinc-950 text-white p-10 lg:p-14 flex flex-col justify-center">
            <Image src={logo} alt="La Ruta de la Garnacha" className="w-[180px] max-w-full h-auto object-contain mb-12" />
            <p className="text-orange-500 text-xs font-bold uppercase tracking-widest mb-4">{t('community')}</p>
            <h1 className="text-4xl lg:text-5xl font-black tracking-tight leading-tight">{t('registrationWelcome')}</h1>
            <p className="text-zinc-400 mt-6 leading-relaxed">{t('registrationDescription')}</p>
            <div className="flex items-center gap-2 text-zinc-400 text-xs mt-12">
              <ShieldCheck className="w-5 h-5 text-orange-500 shrink-0" /> {t('protectedAccess')}
            </div>
          </div>
          <div className="p-8 sm:p-12 flex flex-col justify-center">
            {isConfirm && <div className="w-14 h-14 rounded-2xl bg-orange-50 text-orange-500 flex items-center justify-center mb-6"><MailCheck className="w-7 h-7" /></div>}
            <h2 className="text-3xl font-black text-zinc-900 mb-2">{isConfirm ? (t('verifyEmail')) : (t('createAccount'))}</h2>
            <p className="text-sm text-zinc-500 mb-8">{isConfirm ? (t('registrationCodeInstructions')) : (t('registrationInstructions'))}</p>
            {errorMessage && <div role="alert" className="mb-5 rounded-xl bg-red-50 border border-red-200 p-4 text-sm text-red-700">{errorMessage}</div>}
            {isConfirm && notice === 'resent' && !error && (
              <div role="status" className="mb-5 rounded-xl border border-green-200 bg-green-50 p-4 text-sm text-green-700">
                {t('resendNotice')}
              </div>
            )}
            <AuthForm action={isConfirm ? confirmRegistration : register} className="space-y-5" key={isConfirm ? "confirm" : "request"} requiresCaptcha={!isConfirm} buttonClass={buttonClass} submitContent={isConfirm ? (t('verifyAccount')) : (t('createAccount'))}>
              <input type="hidden" name="locale" value={locale} />
              {isConfirm ? (
                <>
                  <div className="bg-orange-50 border border-orange-100 rounded-xl p-4 text-center">
                    <p className="text-xs text-zinc-500 mb-2">{t('emailWithColon')}</p>
                    <p className="text-sm font-bold text-zinc-900 break-all">{pendingEmail}</p>
                    <Link href={`/${locale}/registro`} className="inline-block mt-3 text-xs font-semibold text-orange-600 hover:underline">{t('changeEmail')}</Link>
                  </div>
                  <p className="text-xs text-zinc-500 leading-relaxed">{t('eligibleCodeNotice')}</p>
                  <div>
                    <label htmlFor="token" className={labelClass}>{t('verificationCode')}</label>
                    <input id="token" name="token" type="text" inputMode="numeric" autoComplete="one-time-code" minLength={8} maxLength={8} pattern="[0-9]{8}" placeholder="00000000" required className={`${inputClass} text-center text-2xl tracking-[0.25em] font-semibold`} />
                    <p className="text-xs text-zinc-500 mt-2 text-center">{t('codeExpiry')}</p>
                  </div>
                </>
              ) : (
                <>
              <div>
                <label htmlFor="email" className={labelClass}>{t('email')}</label>
                <input id="email" name="email" type="email" autoComplete="email" maxLength={254} required placeholder={t('emailPlaceholder')} className={inputClass} />
              </div>
              <div>
                <label htmlFor="password" className={labelClass}>{t('password')}</label>
                <PasswordInput id="password" name="password" autoComplete="new-password" minLength={12} maxLength={72} required className={inputClass} />
                <p className="text-xs text-zinc-500 mt-2">{t('passwordRequirements')}</p>
              </div>
              <div>
                <label htmlFor="confirmation" className={labelClass}>{t('confirmPassword')}</label>
                <PasswordInput id="confirmation" name="confirmation" autoComplete="new-password" minLength={12} maxLength={72} required className={inputClass} />
              </div>
                </>
              )}
            </AuthForm>
            {isConfirm && (
              <div className="mt-6 pt-5 border-t border-zinc-200">
                <p className="text-sm text-zinc-500 text-center mb-3">{t('noCode')}</p>
                <AuthForm action={resendRegistrationCode} className="space-y-3" buttonClass="w-full flex items-center justify-center gap-2 border border-orange-200 bg-orange-50 text-orange-600 hover:bg-orange-100 font-semibold py-3 rounded-xl transition-colors" submitContent={<><RefreshCw className="w-4 h-4" />{t('resendCode')}</>}>
                  <input type="hidden" name="locale" value={locale} />
                </AuthForm>
                <p className="text-xs text-zinc-500 text-center mt-3">{t('resendInstructions')}</p>
              </div>
            )}
            <div className="mt-8 pt-6 border-t border-zinc-200 text-center">
              <p className="text-sm text-zinc-500">{t('alreadyAccount')}{' '}<Link href={`/${locale}/login`} className="font-bold text-orange-600 hover:text-orange-700">{t('signIn')}</Link></p>
            </div>
          </div>
        </div>
      </div>
    </main>
  );
}
