<script setup>
import { computed, onMounted, reactive, ref, watchEffect } from 'vue'

import AccountLink from './AccountLink.vue'
import AdminAccess from './AdminAccess.vue'
import PrivacyPolicy from './PrivacyPolicy.vue'
import SelfRegistration from './SelfRegistration.vue'
import { language, regionalFormats, t } from './i18n.js'

const view = new URLSearchParams(location.search).get('view')
const isAdmin = view === 'admin'
const isPrivacy = view === 'privacy'
const isRegistration = view === 'registro'
const tokenPurpose = location.pathname === '/activar-cuenta' ? 'activar'
  : location.pathname === '/restablecer-contrasena' ? 'recuperar' : null
const portalUrl = computed(() => `/?lang=${language.value}`)
const adminUrl = computed(() => `/?view=admin&lang=${language.value}`)
const privacyUrl = computed(() => `/?view=privacy&lang=${language.value}`)
const iglesia = ref(null)
const logoVersion = ref(0)
const cargaIglesia = ref('cargando')
const secciones = reactive([
  { ruta: 'eventos', titulo: 'upcoming', vacio: 'noEvents' },
  { ruta: 'recaudos', titulo: 'campaigns', vacio: 'noCampaigns' },
].map((seccion) => ({ ...seccion, items: [], siguiente: 0, estado: 'cargando', error: false })))

const nombre = computed(() => iglesia.value?.nombre || t('portal'))
const { dateTime, currency } = regionalFormats(iglesia)
watchEffect(() => {
  const title = isAdmin ? t('admin') : isPrivacy ? t('privacy') : isRegistration ? t('selfRegistration') : tokenPurpose ? t(tokenPurpose === 'activar' ? 'activateAccount' : 'resetPassword') : ''
  document.title = title ? `${title} · ${nombre.value}` : nombre.value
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
    cargaIglesia.value = 'lista'
    logoVersion.value += 1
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
  if (!isAdmin && !isPrivacy && !isRegistration && !tokenPurpose) secciones.forEach((seccion) => void cargarSeccion(seccion))
})
</script>

<template>
  <a class="skip-link" href="#contenido">{{ t('skip') }}</a>
  <header class="site-header" :style="{ borderBlockStartColor: iglesia?.color_principal, borderBlockEndColor: iglesia?.color_secundario }">
    <div class="page-width flex flex-wrap items-center justify-between gap-x-8 gap-y-4 py-4">
      <a class="brand" :href="portalUrl">
        <img :src="iglesia?.logo_url ? `${iglesia.logo_url}?v=${logoVersion}` : '/icon-192.png'" alt="" width="36" height="36">
        <span>{{ nombre }}</span>
      </a>
      <div class="flex flex-wrap items-center gap-x-6 gap-y-3">
        <nav :aria-label="t('navigation')" class="flex flex-wrap gap-x-5 gap-y-2">
          <template v-if="!isAdmin && !isPrivacy && !isRegistration && !tokenPurpose">
            <a href="#eventos">{{ t('eventsNav') }}</a>
            <a href="#recaudos">{{ t('campaigns') }}</a>
            <a href="#contacto">{{ t('contact') }}</a>
            <a :href="`/?view=registro&lang=${language}`">{{ t('selfRegistration') }}</a>
            <a :href="adminUrl">{{ t('admin') }}</a>
          </template>
          <a v-else :href="portalUrl">{{ t('publicPortal') }}</a>
        </nav>
        <select v-model="language" class="language-select" :aria-label="t('language')">
          <option value="es" lang="es">Español</option>
          <option value="en" lang="en">English</option>
        </select>
      </div>
    </div>
  </header>

  <AccountLink v-if="tokenPurpose" :purpose="tokenPurpose" :admin-url="adminUrl" />
  <AdminAccess v-else-if="isAdmin" :date-time="dateTime" @institution-changed="cargarIglesia" />
  <PrivacyPolicy v-else-if="isPrivacy" :date-time="dateTime" />
  <SelfRegistration v-else-if="isRegistration" :privacy-url="privacyUrl" />
  <main v-else id="contenido" tabindex="-1">
    <section class="hero">
      <div class="page-width hero-content">
        <h1>{{ t('welcome') }}</h1>
        <p>{{ t('introduction') }}</p>
        <a class="button button-light" href="#eventos">{{ t('viewEvents') }} <span aria-hidden="true">↓</span></a>
      </div>
    </section>

    <div class="page-width content">
      <div class="info-panel grid gap-8 sm:grid-cols-2" :aria-busy="cargaIglesia === 'cargando'">
        <section aria-labelledby="horarios-titulo">
          <h2 id="horarios-titulo">{{ t('hours') }}</h2>
          <p v-if="cargaIglesia === 'cargando'" role="status">{{ t('loadingHours') }}</p>
          <p v-else-if="cargaIglesia === 'error'" role="status">{{ t('failedHours') }}</p>
          <ul v-else-if="iglesia?.horarios.length" class="space-y-1">
            <li v-for="(horario, indice) in iglesia.horarios" :key="indice">{{ horario }}</li>
          </ul>
          <p v-else>{{ t('noHours') }}</p>
        </section>
        <section id="contacto" aria-labelledby="contacto-titulo">
          <h2 id="contacto-titulo">{{ t('contact') }}</h2>
          <p v-if="cargaIglesia === 'cargando'" role="status">{{ t('loadingContact') }}</p>
          <template v-else-if="cargaIglesia === 'error'">
            <p role="status">{{ t('failedContact') }}</p>
            <button type="button" class="text-button" @click="cargarIglesia">{{ t('retry') }}</button>
          </template>
          <address v-else-if="iglesia?.direccion || iglesia?.correo || iglesia?.telefono" class="space-y-1 not-italic">
            <p v-if="iglesia.direccion">{{ iglesia.direccion }}</p>
            <p v-if="iglesia.correo">{{ iglesia.correo }}</p>
            <p v-if="iglesia.telefono">{{ iglesia.telefono }}</p>
          </address>
          <p v-else>{{ t('noContact') }}</p>
        </section>
      </div>

      <section v-for="seccion in secciones" :id="seccion.ruta" :key="seccion.ruta" class="listing"
        :aria-labelledby="`${seccion.ruta}-titulo`" :aria-busy="seccion.estado === 'cargando'">
        <h2 :id="`${seccion.ruta}-titulo`">{{ t(seccion.titulo) }}</h2>
        <ul v-if="seccion.items.length" class="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          <li v-for="item in seccion.items" :key="item.id" class="listing-card">
            <article>
              <p v-if="item.inicio" class="event-time">
                <time :datetime="item.inicio">{{ dateTime.format(new Date(item.inicio)) }}</time>
              </p>
              <h3>{{ item.nombre }}</h3>
              <p v-if="item.inicio" class="event-kind">{{ t(item.es_de_pago ? 'paid' : 'free') }}</p>
              <p v-if="item.precio_publico && currency">{{ currency.format(item.precio_publico) }}</p>
              <p v-if="item.descripcion">{{ item.descripcion }}</p>
            </article>
          </li>
        </ul>
        <p v-if="seccion.estado === 'cargando'" role="status">{{ t('loading') }}</p>
        <p v-else-if="seccion.error" role="status">{{ t('failedContent') }}</p>
        <p v-else-if="!seccion.items.length" class="empty-state">{{ t(seccion.vacio) }}</p>
        <button v-if="seccion.error || (seccion.items.length && seccion.siguiente !== null)"
          type="button" class="text-button" :disabled="seccion.estado === 'cargando'"
          @click="cargarSeccion(seccion)">{{ t(seccion.error ? 'retry' : 'more') }}</button>
      </section>
    </div>
  </main>

  <footer class="site-footer">
    <div class="page-width flex flex-wrap justify-between gap-3"><span>{{ nombre }}</span><a class="underline" :href="privacyUrl">{{ t('privacy') }}</a></div>
  </footer>
</template>
