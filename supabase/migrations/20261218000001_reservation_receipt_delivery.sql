alter table public.compras
  add column if not exists reserva_correo_estado text not null default 'pendiente',
  add column if not exists reserva_correo_intento_en timestamptz,
  add column if not exists reserva_correo_enviado_en timestamptz,
  add column if not exists reserva_correo_referencia text,
  add column if not exists reserva_correo_error text;

alter table public.compras
  drop constraint if exists compras_reserva_correo_estado_check;

alter table public.compras
  add constraint compras_reserva_correo_estado_check
  check (reserva_correo_estado in ('pendiente', 'enviando', 'enviado', 'error'));

comment on column public.compras.reserva_correo_estado is
  'Estado del envío del comprobante PNG de una reserva presencial.';

