<script setup>
import { computed, onMounted, reactive, ref } from 'vue'

const iglesia = ref(null)
const cargaIglesia = ref('cargando')
const secciones = reactive([
  { ruta: 'eventos', titulo: 'Próximos eventos', vacio: 'Por ahora no hay eventos publicados.' },
  { ruta: 'recaudos', titulo: 'Campañas', vacio: 'Por ahora no hay campañas publicadas.' },
].map((seccion) => ({ ...seccion, items: [], siguiente: 0, estado: 'cargando', error: false })))

const nombre = computed(() => iglesia.value?.nombre || 'Portal de la iglesia')
const formatoFecha = computed(() => {
  const opciones = { dateStyle: 'full', timeStyle: 'short' }
  try {
    return new Intl.DateTimeFormat('es', { ...opciones, timeZone: iglesia.value?.zona_horaria ?? 'UTC' })
  } catch (error) {
    if (!(error instanceof RangeError)) throw error
    return new Intl.DateTimeFormat('es', { ...opciones, timeZone: 'UTC' })
  }
})

async function consultar(ruta) {
  const respuesta = await fetch(`/api/v1/public/${ruta}`, {
    signal: AbortSignal.timeout(10_000),
  })
  if (!respuesta.ok) throw new Error('No se pudo consultar el portal.')
  return respuesta.json()
}

async function cargarIglesia() {
  cargaIglesia.value = 'cargando'
  try {
    iglesia.value = await consultar('iglesia')
    document.title = nombre.value
    cargaIglesia.value = 'lista'
  } catch {
    cargaIglesia.value = 'error'
  }
}

async function cargarSeccion(seccion) {
  seccion.estado = 'cargando'
  seccion.error = false
  try {
    const pagina = await consultar(`${seccion.ruta}?limite=6&offset=${seccion.siguiente}`)
    const ids = new Set(seccion.items.map((item) => item.id))
    seccion.items.push(...pagina.items.filter((item) => !ids.has(item.id)))
    seccion.siguiente = pagina.siguiente_offset
  } catch {
    seccion.error = true
  } finally {
    seccion.estado = 'lista'
  }
}

onMounted(() => {
  void cargarIglesia()
  secciones.forEach((seccion) => void cargarSeccion(seccion))
})
</script>

<template>
  <a class="skip-link" href="#contenido">Saltar al contenido</a>
  <header class="site-header">
    <div class="page-width flex flex-wrap items-center justify-between gap-x-8 gap-y-4 py-4">
      <a class="brand" href="/">
        <img src="/icon-192.png" alt="" width="36" height="36">
        <span>{{ nombre }}</span>
      </a>
      <nav aria-label="Navegación principal" class="flex flex-wrap gap-x-6 gap-y-2">
        <a href="#eventos">Eventos</a>
        <a href="#recaudos">Campañas</a>
        <a href="#contacto">Contacto</a>
      </nav>
    </div>
  </header>

  <main id="contenido" tabindex="-1">
    <section class="hero">
      <div class="page-width hero-content">
        <h1>Bienvenido a<br>nuestra comunidad</h1>
        <p>Conoce nuestros horarios, próximos eventos y campañas.</p>
        <a class="button button-light" href="#eventos">Ver próximos eventos <span aria-hidden="true">↓</span></a>
      </div>
    </section>

    <div class="page-width content">
      <div class="info-panel grid gap-8 sm:grid-cols-2" :aria-busy="cargaIglesia === 'cargando'">
        <section aria-labelledby="horarios-titulo">
          <h2 id="horarios-titulo">Nuestros horarios</h2>
          <p v-if="cargaIglesia === 'cargando'" role="status">Cargando horarios…</p>
          <p v-else-if="cargaIglesia === 'error'" role="status">No se pudieron cargar los horarios.</p>
          <ul v-else-if="iglesia?.horarios.length" class="space-y-1">
            <li v-for="(horario, indice) in iglesia.horarios" :key="indice">{{ horario }}</li>
          </ul>
          <p v-else>Aún no hay horarios publicados.</p>
        </section>
        <section id="contacto" aria-labelledby="contacto-titulo">
          <h2 id="contacto-titulo">Contacto</h2>
          <p v-if="cargaIglesia === 'cargando'" role="status">Cargando información…</p>
          <template v-else-if="cargaIglesia === 'error'">
            <p role="status">La información de contacto no está disponible.</p>
            <button type="button" class="text-button" @click="cargarIglesia">Reintentar</button>
          </template>
          <address v-else-if="iglesia?.direccion || iglesia?.correo || iglesia?.telefono" class="space-y-1 not-italic">
            <p v-if="iglesia.direccion">{{ iglesia.direccion }}</p>
            <p v-if="iglesia.correo">{{ iglesia.correo }}</p>
            <p v-if="iglesia.telefono">{{ iglesia.telefono }}</p>
          </address>
          <p v-else>Aún no hay información de contacto publicada.</p>
        </section>
      </div>

      <section v-for="seccion in secciones" :id="seccion.ruta" :key="seccion.ruta" class="listing"
        :aria-labelledby="`${seccion.ruta}-titulo`" :aria-busy="seccion.estado === 'cargando'">
        <h2 :id="`${seccion.ruta}-titulo`">{{ seccion.titulo }}</h2>
        <ul v-if="seccion.items.length" class="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          <li v-for="item in seccion.items" :key="item.id" class="listing-card">
            <article>
              <p v-if="item.inicio" class="event-time">
                <time :datetime="item.inicio">{{ formatoFecha.format(new Date(item.inicio)) }}</time>
              </p>
              <h3>{{ item.nombre }}</h3>
              <p v-if="item.inicio" class="event-kind">{{ item.es_de_pago ? 'Evento de pago' : 'Evento gratuito' }}</p>
              <p v-if="item.descripcion">{{ item.descripcion }}</p>
            </article>
          </li>
        </ul>
        <p v-if="seccion.estado === 'cargando'" role="status">Cargando…</p>
        <p v-else-if="seccion.error" role="status">No se pudo cargar el contenido.</p>
        <p v-else-if="!seccion.items.length" class="empty-state">{{ seccion.vacio }}</p>
        <button v-if="seccion.error || (seccion.items.length && seccion.siguiente !== null)"
          type="button" class="text-button" :disabled="seccion.estado === 'cargando'"
          @click="cargarSeccion(seccion)">{{ seccion.error ? 'Reintentar' : 'Ver más' }}</button>
      </section>
    </div>
  </main>

  <footer class="site-footer">
    <div class="page-width">{{ nombre }}</div>
  </footer>
</template>
