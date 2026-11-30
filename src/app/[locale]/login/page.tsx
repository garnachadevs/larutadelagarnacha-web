import Image from 'next/image';
import Link from 'next/link';
import { redirect } from 'next/navigation';
import AuthForm from '@/components/auth/AuthForm';
import PasswordInput from '@/components/auth/PasswordInput';
import logo from '../../../../public/brand/lrg_2.png';
import { ArrowLeft, ShieldCheck, CheckCircle2 } from 'lucide-react';
import { login } from '@/app/actions/auth';
import { createClient } from '@/utils/supabase/server';

interface Props {
  params: Promise<{ locale: string }>;
  searchParams: Promise<{ step?: string; error?: string; notice?: string }>;
}

const inputClass = 'w-full border border-zinc-300 rounded-xl px-4 py-3 text-zinc-900 outline-none focus:border-orange-500 focus:ring-2 focus:ring-orange-500/20';
const buttonClass = 'w-full bg-orange-500 hover:bg-orange-600 text-white font-bold py-4 rounded-xl shadow-lg shadow-orange-500/20 transition-colors';
const labelClass = 'block text-sm font-bold text-zinc-700 mb-2';

export default async function LoginPage({ params, searchParams }: Props) {
  const { locale } = await params;
  const { error, notice } = await searchParams;
  const isEn = locale === 'en';
  const supabase = await createClient();
  const { data, error: authError } = await supabase.auth.getUser();
  if (!authError && data.user) redirect(`/${locale}/mi-cuenta`);
  return (
    <main className="min-h-screen bg-neutral-50 pt-32 pb-20 px-4 sm:px-6">
      <div className="max-w-5xl mx-auto">
        <Link href={`/${locale}`} className="inline-flex items-center gap-2 text-sm font-semibold text-zinc-600 hover:text-orange-600 mb-6">
          <ArrowLeft className="w-4 h-4" /> {isEn ? 'Back to home' : 'Volver al inicio'}
        </Link>
        <div className="grid md:grid-cols-2 rounded-3xl overflow-hidden bg-white border border-zinc-200 shadow-xl">
          <div className="bg-zinc-950 text-white p-10 lg:p-14 flex flex-col justify-center">
            <Image src={logo} alt="La Ruta de la Garnacha" className="w-[180px] max-w-full h-auto object-contain mb-12" />
            <p className="text-orange-500 text-xs font-bold uppercase tracking-widest mb-4">{isEn ? 'Garnachero Community' : 'Comunidad Garnachera'}</p>
            <h1 className="text-4xl lg:text-5xl font-black tracking-tight leading-tight">{isEn ? 'Welcome, garnachero.' : 'Bienvenido, garnachero.'}</h1>
            <p className="text-zinc-400 mt-6 leading-relaxed">{isEn ? 'Your tours, purchases and experiences in one place.' : 'Tus tours, compras y experiencias en un mismo lugar.'}</p>
            <div className="flex items-center gap-2 text-zinc-400 text-xs mt-12">
              <ShieldCheck className="w-5 h-5 text-orange-500 shrink-0" /> {isEn ? 'Protected account access' : 'Acceso protegido a tu cuenta'}
            </div>
          </div>
          <div className="p-8 sm:p-12 flex flex-col justify-center">
            <h2 className="text-3xl font-black text-zinc-900 mb-2">{isEn ? 'Sign in' : 'Iniciar sesión'}</h2>
            <p className="text-sm text-zinc-500 mb-8">{isEn ? 'Enter your account details.' : 'Ingresa los datos de tu cuenta.'}</p>
            {notice === 'password-reset' && !error && (
              <div role="status" className="mb-5 rounded-xl border border-green-200 bg-green-50 p-4 text-sm text-green-700 flex items-start gap-3">
                <CheckCircle2 className="w-5 h-5 shrink-0" />
                <div><p className="font-bold mb-1">{isEn ? 'Password updated' : 'Contraseña actualizada'}</p><p>{isEn ? 'You can now sign in with your new password.' : 'Ya puedes iniciar sesión con tu nueva contraseña.'}</p></div>
              </div>
            )}
            {error && <div role="alert" className="mb-5 rounded-xl bg-red-50 border border-red-200 p-4 text-sm text-red-700">{error === 'captcha' ? (isEn ? 'Security verification failed. Please try again.' : 'No se pudo verificar la seguridad. Inténtalo nuevamente.') : (isEn ? 'Unable to sign in. Check your credentials or try again later.' : 'No fue posible iniciar sesión. Verifica tus datos o inténtalo más tarde.')}</div>}
            <AuthForm action={login} className="space-y-5" isEn={isEn} buttonClass={buttonClass} submitContent={isEn ? 'Sign in' : 'Iniciar sesión'}>
              <input type="hidden" name="locale" value={locale} />
              <div>
                <label htmlFor="email" className={labelClass}>{isEn ? 'Email address' : 'Correo electrónico'}</label>
                <input id="email" name="email" type="email" autoComplete="email" maxLength={254} required placeholder="correo@ejemplo.com" className={inputClass} />
              </div>
              <div>
                <label htmlFor="password" className={labelClass}>{isEn ? 'Password' : 'Contraseña'}</label>
                <PasswordInput isEn={isEn} id="password" name="password" autoComplete="current-password" maxLength={1024} required className={inputClass} />
                <div className="flex justify-end mt-3"><Link href={`/${locale}/recuperar-contrasena`} className="text-xs font-semibold text-orange-600 hover:underline">{isEn ? 'Forgot your password?' : '¿Olvidaste tu contraseña?'}</Link></div>
              </div>
            </AuthForm>
            <div className="mt-6 pt-6 border-t border-zinc-200 text-center">
              <p className="text-sm text-zinc-500">{isEn ? 'Don’t have an account?' : '¿Todavía no tienes cuenta?'}</p>
              <Link href={`/${locale}/registro`} className="mt-3 flex items-center justify-center w-full py-3 rounded-xl border border-zinc-300 font-bold text-zinc-900 hover:border-orange-500 hover:text-orange-600 transition-colors">{isEn ? 'Create account' : 'Crear cuenta'}</Link>
            </div>
            <p className="text-xs text-zinc-400 mt-6 text-center">{isEn ? 'Account access is currently in testing.' : 'El acceso a cuentas se encuentra en fase de pruebas.'}</p>
          </div>
        </div>
      </div>
    </main>
  );
}
