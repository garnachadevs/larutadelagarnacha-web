'use server';

import { redirect, notFound } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { requireAdminPanel } from '@/lib/admin-auth';
import { PRODUCT_UUID, GALLERY_VERSION } from '@/lib/product-image-rules';

type Feedback = null | 'archiveError' | 'archiveBusy' | 'archiveChanged' | 'archiveBlocked';

export async function changeArchive(_previous: Feedback, form: FormData): Promise<Feedback> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const id = form.get('id');
  const version = form.get('version');
  const decision = form.get('decision');
  if (typeof id !== 'string' || !PRODUCT_UUID.test(id) ||
      typeof version !== 'string' || !GALLERY_VERSION.test(version) ||
      (decision !== 'archive' && decision !== 'restore')) return 'archiveError';
  const archive = decision === 'archive';
  const current = await supabase.rpc('obtener_archivo_producto_admin', { p_producto_id: id });
  if (current.error?.code === '42501') notFound();
  const row = Array.isArray(current.data) && current.data.length === 1 ? current.data[0] : null;
  if (current.error || !row || row.id !== id || typeof row.slug !== 'string' ||
      !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(row.slug)) return 'archiveError';
  if (row.version !== version || (archive ? !['borrador', 'publicado'].includes(row.estado)
    : row.estado !== 'archivado')) return 'archiveChanged';
  if (Number(row.reservadas) !== 0 || row.pedido_activo !== false) return 'archiveBlocked';
  const { data, error } = await supabase.rpc('cambiar_archivo_producto_admin', {
    p_producto_id: id, p_archivar: archive, p_version: version,
  });
  if (error?.code === '42501') notFound();
  if (error?.code === '55P03' || error?.code === '40P01') return 'archiveBusy';
  if (error?.code === '40001' || error?.code === '23514') return 'archiveChanged';
  if (error || data !== id) return 'archiveError';
  for (const lang of ['es', 'en']) {
    const base = '/' + lang;
    revalidatePath(base + '/admin');
    revalidatePath(base + '/admin/productos');
    revalidatePath(base + '/admin/productos/' + id, 'layout');
    revalidatePath(base + '/tienda/' + row.slug);
    revalidatePath(base + '/tienda');
    revalidatePath(base);
  }
  redirect('/' + locale + '/admin/productos');
}
