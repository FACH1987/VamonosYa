-- Agrega Sébaco al catálogo disponible para pasajeros y cooperativas.
with destino_sebaco as (
  insert into public.destinos (
    departamento_id,
    nombre,
    municipio,
    activo
  )
  values (12, 'Sébaco', 'Sébaco', true)
  on conflict (departamento_id, nombre) do update
    set municipio = excluded.municipio,
        activo = true
  returning id
)
insert into public.terminales (
  destino_id,
  nombre,
  direccion,
  activo
)
select
  id,
  'Terminal Sébaco',
  'Dirección pendiente de confirmar',
  true
from destino_sebaco
on conflict (destino_id, nombre) do update
  set activo = true;
