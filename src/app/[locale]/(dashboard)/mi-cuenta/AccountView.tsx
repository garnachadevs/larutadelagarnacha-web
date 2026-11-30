'use client';

import { useState, type FormEvent } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { User, Package, Phone, Mail, Shield } from 'lucide-react';
import { useLocale, useTranslations } from 'next-intl';
import Link from 'next/link';
import AvatarBuilder from '@/components/avatar/AvatarBuilder';
import AvatarCanvas from '@/components/avatar/AvatarCanvas';
import type { AvatarConfig } from '@/components/avatar/avatarConstants';
import type { AccountProfile } from '@/lib/profile-display';
import { saveAvatar, saveProfile } from '@/app/actions/profile';

export default function AccountView({ initialProfile }: { initialProfile: AccountProfile }) {
  const t = useTranslations('AccountPage');
  const locale = useLocale();
  const isEn = locale === 'en';
  const [profile, setProfile] = useState(initialProfile);
  const [editing, setEditing] = useState(false);
  const [avatarOpen, setAvatarOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ success: boolean; text: string } | null>(null);
  const name = [profile.nombre, profile.apellido].filter(Boolean).join(' ');
  const fallback = isEn ? 'Not provided' : 'Sin registrar';
  const failure = isEn ? 'Changes could not be saved. Please try again.' : 'No fue posible guardar los cambios. Inténtalo nuevamente.';
  const expired = isEn ? 'Your session has expired. Sign in again.' : 'Tu sesión ha expirado. Inicia sesión nuevamente.';

  async function handleProfile(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    const formData = new FormData(event.currentTarget);
    setBusy(true); setMessage(null);
    try {
      const result = await saveProfile(formData);
      if (!result.ok) {
        setMessage({ success: false, text: result.reason === 'unauthenticated' ? expired : failure });
        return;
      }
      setProfile(prev => ({ ...prev, ...result.data }));
      setEditing(false);
      setMessage({ success: true, text: isEn ? 'Profile saved.' : 'Perfil guardado.' });
    } catch {
      setMessage({ success: false, text: failure });
    } finally { setBusy(false); }
  }

  async function handleAvatar(config: AvatarConfig) {
    if (busy) return;
    setBusy(true); setMessage(null);
    try {
      const result = await saveAvatar(config);
      if (!result.ok) {
        setMessage({ success: false, text: result.reason === 'unauthenticated' ? expired : failure });
        return;
      }
      setProfile(prev => ({ ...prev, avatar_config: result.data }));
      setAvatarOpen(false);
      setMessage({ success: true, text: isEn ? 'Avatar saved.' : 'Avatar guardado.' });
    } catch {
      setMessage({ success: false, text: failure });
    } finally { setBusy(false); }
  }

  return (
    <div className="space-y-6">
      <motion.div initial={{ opacity: 0, y: -20 }} animate={{ opacity: 1, y: 0 }}>
        <h1 className="text-3xl font-bold text-neutral-900">{t('greeting', { name: profile.nombre || 'Garnachero' })} 🌮</h1>
        <p className="text-neutral-500 mt-1">{t('subtitle')}</p>
      </motion.div>
      {message && <div role={message.success ? 'status' : 'alert'} className={`rounded-xl border p-3 text-sm ${message.success ? 'border-green-200 bg-green-50 text-green-800' : 'border-red-200 bg-red-50 text-red-800'}`}>{message.text}</div>}
      <div className="grid grid-cols-1 xl:grid-cols-3 gap-6">
        <motion.div initial={{ opacity: 0, scale: 0.95 }} animate={{ opacity: 1, scale: 1 }} transition={{ delay: 0.1 }} className="col-span-1 bg-white border border-neutral-200 rounded-3xl p-6 flex flex-col items-center text-center shadow-sm">
          <button type="button" disabled={busy} aria-label={t('editAvatar')} onClick={() => { setMessage(null); setAvatarOpen(true); }} className="relative mb-4 group cursor-pointer rounded-full border-4 border-orange-500/30 transition-transform hover:scale-105 disabled:opacity-50">
            <AvatarCanvas config={profile.avatar_config} className="w-32 h-32" />
            <span className="absolute inset-0 bg-black/40 rounded-full opacity-0 group-hover:opacity-100 group-focus-visible:opacity-100 transition-opacity z-10 flex items-center justify-center"><span className="text-white text-xs font-semibold">{t('editAvatar')}</span></span>
          </button>
          <h2 className="text-xl font-bold text-neutral-900">{name || 'Garnachero'}</h2>
          <p className="text-sm text-neutral-500 mt-1">{t('memberSince', { year: new Date(profile.fecha_creacion).getUTCFullYear() })}</p>
        </motion.div>
        <motion.div initial={{ opacity: 0, scale: 0.95 }} animate={{ opacity: 1, scale: 1 }} transition={{ delay: 0.2 }} className="col-span-1 xl:col-span-2 bg-white border border-neutral-200 rounded-3xl p-6 shadow-sm flex flex-col min-w-0">
          <div className="flex justify-between items-center mb-6">
            <h3 className="text-lg font-bold flex items-center gap-2 text-neutral-900"><User className="w-5 h-5 text-orange-500" />{t('yourData')}</h3>
            {!editing && <button type="button" disabled={busy} onClick={() => { setMessage(null); setEditing(true); }} className="text-sm text-orange-600 hover:text-orange-700 font-semibold disabled:opacity-50">{t('edit')}</button>}
          </div>
          {editing ? (
            <form onSubmit={handleProfile} className="space-y-4">
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                <label className="text-sm font-semibold text-neutral-700">{isEn ? 'First name' : 'Nombre'}<input name="nombre" autoComplete="given-name" maxLength={100} defaultValue={profile.nombre ?? ''} className="mt-1 w-full rounded-xl border border-neutral-300 px-3 py-2 text-neutral-900" /></label>
                <label className="text-sm font-semibold text-neutral-700">{isEn ? 'Last name' : 'Apellidos'}<input name="apellido" autoComplete="family-name" maxLength={100} defaultValue={profile.apellido ?? ''} className="mt-1 w-full rounded-xl border border-neutral-300 px-3 py-2 text-neutral-900" /></label>
                <label className="text-sm font-semibold text-neutral-700 sm:col-span-2">{t('phoneLabel')}<input name="telefono" type="tel" autoComplete="tel" maxLength={32} defaultValue={profile.telefono ?? ''} className="mt-1 w-full rounded-xl border border-neutral-300 px-3 py-2 text-neutral-900" /></label>
              </div>
              <div className="flex flex-wrap gap-3">
                <button disabled={busy} type="submit" className="rounded-xl bg-orange-500 hover:bg-orange-600 px-5 py-2.5 text-white text-sm font-bold disabled:opacity-50">{busy ? (isEn ? 'Saving…' : 'Guardando…') : (isEn ? 'Save changes' : 'Guardar cambios')}</button>
                <button disabled={busy} type="button" onClick={() => setEditing(false)} className="rounded-xl border border-neutral-300 px-5 py-2.5 text-sm font-semibold text-neutral-700 disabled:opacity-50">{isEn ? 'Cancel' : 'Cancelar'}</button>
              </div>
            </form>
          ) : (
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-6 flex-1 content-start">
              <div className="space-y-1"><p className="text-xs text-neutral-500 flex items-center gap-1"><User className="w-3 h-3" />{isEn ? 'Name' : 'Nombre'}</p><p className="font-medium text-neutral-800 break-words">{name || fallback}</p></div>
              <div className="space-y-1"><p className="text-xs text-neutral-500 flex items-center gap-1"><Mail className="w-3 h-3" />{t('emailLabel')}</p><p className="font-medium text-neutral-800 break-all">{profile.email || fallback}</p></div>
              <div className="space-y-1"><p className="text-xs text-neutral-500 flex items-center gap-1"><Phone className="w-3 h-3" />{t('phoneLabel')}</p><p className="font-medium text-neutral-800 break-words">{profile.telefono || t('phoneFallback')}</p></div>
              <div className="space-y-1"><p className="text-xs text-neutral-500 flex items-center gap-1"><Shield className="w-3 h-3" />{t('userIdLabel')}</p><p className="font-medium text-xs text-neutral-800 break-all">{profile.id}</p></div>
            </div>
          )}
        </motion.div>
        <motion.div initial={{ opacity: 0, y: 20 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: 0.3 }} className="col-span-1 xl:col-span-3 bg-white border border-neutral-200 rounded-3xl p-6 shadow-sm">
          <div className="flex flex-wrap justify-between items-center gap-3 mb-6"><h3 className="text-lg font-bold flex items-center gap-2 text-neutral-900"><Package className="w-5 h-5 text-orange-500" />{t('recentOrders')}</h3><Link href={`/${locale}/mis-pedidos`} className="text-sm font-semibold text-orange-600 hover:text-orange-700">{t('viewHistory')}</Link></div>
          <div className="rounded-2xl border border-neutral-100 bg-neutral-50 p-5 text-sm text-neutral-600">{isEn ? 'Order history is not yet connected.' : 'El historial de pedidos todavía no está conectado.'}</div>
        </motion.div>
      </div>
      <AnimatePresence>
        {avatarOpen && <AvatarBuilder initialConfig={profile.avatar_config} onClose={() => { if (!busy) setAvatarOpen(false); }} onSave={config => { void handleAvatar(config); }} />}
      </AnimatePresence>
      {avatarOpen && (busy || (message && !message.success)) && <div role={busy ? 'status' : 'alert'} className="fixed bottom-4 left-1/2 -translate-x-1/2 z-[100] max-w-[90vw] rounded-xl bg-neutral-900 px-5 py-3 text-sm text-white shadow-xl">{busy ? (isEn ? 'Saving avatar…' : 'Guardando avatar…') : message?.text}</div>}
    </div>
  );
}
