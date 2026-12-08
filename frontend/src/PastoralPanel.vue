<script setup>
import { onMounted, ref } from 'vue'

import AccountManagement from './AccountManagement.vue'
import CodesPanel from './CodesPanel.vue'
import InstitutionSettings from './InstitutionSettings.vue'
import { t } from './i18n.js'

defineProps({ dateTime: { type: Intl.DateTimeFormat, required: true }, accountId: { type: Number, required: true } })
const emit = defineEmits(['session-ended', 'institution-changed'])

const section = ref('eventos')
const items = ref([])
const next = ref(0)
const loading = ref(false)
const error = ref('')
const draftVersion = ref('')
const draftText = ref('')
const policyNotice = ref('')
const publishing = ref(false)
const states = {
  borrador: 'draft', activo: 'active', finalizado: 'finished',
  cerrado: 'closed', cancelado: 'cancelled', archivado: 'archived',
}
const actionNames = {
  iniciar_sesion: 'openSession', cerrar_sesion: 'closeSession', cambiar_publicacion: 'changedPublication', publicar_politica: 'policyPublished',
}
const entityNames = { usuario: 'users', eventos: 'eventsNav', recaudos: 'campaignsAdmin', politica_privacidad: 'privacy' }

async function load() {
  loading.value = true
  error.value = ''
  try {
    const path = section.value === 'auditoria' || section.value === 'politicas-privacidad'
      ? section.value : `publicaciones/${section.value}`
    const response = await fetch(`/api/v1/admin/${path}?offset=${next.value}`)
    if (response.status === 401 || response.status === 403) emit('session-ended')
    if (!response.ok) throw new Error('admin')
    const page = await response.json()
    const existing = new Set(items.value.map((item) => item.id))
    items.value.push(...page.items.filter((item) => !existing.has(item.id)))
    next.value = page.siguiente_offset
  } catch {
    error.value = 'failedContent'
  } finally {
    loading.value = false
  }
}

async function selectSection(selected) {
  section.value = selected
  items.value = []
  next.value = 0
  if (!['usuarios', 'institucion', 'codigos'].includes(selected)) await load()
}

async function save(item) {
  item.saving = true
  item.notice = ''
  try {
    const response = await fetch(`/api/v1/admin/publicaciones/${section.value}/${item.id}`, {
      method: 'PATCH',
      headers: { 'X-Abonos-Request': '1', 'Content-Type': 'application/json' },
      body: JSON.stringify({ publico: item.publico, publicado: item.publicado }),
    })
    if (response.status === 401 || response.status === 403) emit('session-ended')
    if (response.status === 409) item.notice = 'invalidPublication'
    else if (!response.ok) throw new Error('publication')
    else item.notice = 'saved'
  } catch {
    item.notice = 'sessionFailed'
  } finally {
    item.saving = false
  }
}

async function publishPolicy() {
  publishing.value = true
  policyNotice.value = ''
  try {
    const response = await fetch('/api/v1/admin/politicas-privacidad', {
      method: 'POST',
      headers: { 'X-Abonos-Request': '1', 'Content-Type': 'application/json' },
      body: JSON.stringify({ version: draftVersion.value, contenido: draftText.value }),
    })
    if (response.status === 401 || response.status === 403) emit('session-ended')
    if (response.status === 409) policyNotice.value = 'duplicateVersion'
    else if (!response.ok) throw new Error('policy')
    else {
      draftVersion.value = ''
      draftText.value = ''
      policyNotice.value = 'saved'
      await selectSection('politicas-privacidad')
    }
  } catch {
    policyNotice.value = 'sessionFailed'
  } finally {
    publishing.value = false
  }
}

onMounted(load)
</script>

<template>
  <section class="listing space-y-4" :aria-busy="loading">
    <h2>{{ t(section === 'auditoria' ? 'audit' : section === 'politicas-privacidad' ? 'privacy' : section === 'usuarios' ? 'users' : section === 'institucion' ? 'institution' : section === 'codigos' ? 'codes' : 'publications') }}</h2>
    <div class="flex flex-wrap gap-4">
      <button v-for="[value, name] in [['eventos', 'eventsNav'], ['recaudos', 'campaignsAdmin'], ['politicas-privacidad', 'privacy'], ['usuarios', 'users'], ['institucion', 'institution'], ['codigos', 'codes'], ['auditoria', 'audit']]"
        :key="value" type="button" class="text-button" :aria-pressed="section === value"
        :disabled="loading || publishing || items.some((item) => item.saving)" @click="selectSection(value)">
        {{ t(name) }}
      </button>
    </div>

    <p v-if="loading" role="status">{{ t('loading') }}</p>
    <p v-else-if="error" role="alert">{{ t(error) }}</p>
    <p v-else-if="!['usuarios', 'institucion', 'codigos'].includes(section) && !items.length">{{ t('noAdminItems') }}</p>

    <AccountManagement v-if="section === 'usuarios'" :account-id="accountId" @session-ended="emit('session-ended')" />
    <InstitutionSettings v-else-if="section === 'institucion'" @session-ended="emit('session-ended')"
      @institution-changed="emit('institution-changed')" />
    <CodesPanel v-else-if="section === 'codigos'" :date-time="dateTime" @session-ended="emit('session-ended')" />
    <ul v-else-if="section === 'auditoria'" class="space-y-3">
      <li v-for="item in items" :key="item.id" class="listing-card">
        <h3>{{ actionNames[item.accion] ? t(actionNames[item.accion]) : item.accion }}</h3>
        <dl class="mt-2 grid gap-2 sm:grid-cols-2">
          <div><dt>{{ t('date') }}</dt><dd>{{ dateTime.format(new Date(item.fecha)) }}</dd></div>
          <div><dt>{{ t('actor') }}</dt><dd>{{ item.actor_id ?? t('system') }} · {{ t(item.rol) ?? item.rol }}</dd></div>
          <div><dt>{{ t('entity') }}</dt><dd>{{ entityNames[item.entidad] ? t(entityNames[item.entidad]) : item.entidad }} {{ item.entidad_id }}</dd></div>
          <div><dt>{{ t('origin') }}</dt><dd>{{ item.origen }}</dd></div>
          <div><dt>{{ t('result') }}</dt><dd>{{ item.resultado === 'exito' ? t('success') : item.resultado }}</dd></div>
          <div v-if="item.motivo"><dt>{{ t('reason') }}</dt><dd>{{ item.motivo }}</dd></div>
          <div v-if="item.antes"><dt>{{ t('previous') }}</dt><dd>{{ JSON.stringify(item.antes) }}</dd></div>
          <div v-if="item.despues"><dt>{{ t('after') }}</dt><dd>{{ JSON.stringify(item.despues) }}</dd></div>
          <div class="sm:col-span-2"><dt>{{ t('correlation') }}</dt><dd class="break-all">{{ item.correlacion }}</dd></div>
        </dl>
      </li>
    </ul>

    <template v-else-if="section === 'politicas-privacidad'">
      <form class="info-panel access-card space-y-3" @submit.prevent="publishPolicy">
        <label for="policy-version">{{ t('policyVersion') }}</label>
        <input id="policy-version" v-model="draftVersion" required maxlength="80">
        <label for="policy-text">{{ t('policyText') }}</label>
        <textarea id="policy-text" v-model="draftText" required maxlength="50000" rows="6"></textarea>
        <button class="button button-primary" type="submit" :disabled="publishing">{{ t('publishPolicy') }}</button>
        <p v-if="policyNotice" role="status">{{ t(policyNotice) }}</p>
      </form>
      <ul class="space-y-3">
        <li v-for="item in items" :key="item.id" class="listing-card">
          <details>
            <summary>{{ t('policyVersion') }} {{ item.version }} · {{ dateTime.format(new Date(item.publicada)) }}</summary>
            <p class="mt-3 whitespace-pre-wrap">{{ item.contenido }}</p>
          </details>
        </li>
      </ul>
    </template>

    <ul v-else class="space-y-3">
      <li v-for="item in items" :key="item.id" class="listing-card">
        <form class="space-y-3" @submit.prevent="save(item)">
          <h3>{{ item.nombre }}</h3>
          <p>{{ t('recordState') }} · {{ t(states[item.estado]) ?? item.estado }}</p>
          <fieldset class="flex flex-wrap items-center gap-4" :disabled="item.saving">
            <label class="flex items-center gap-2">
              <input v-model="item.publico" type="checkbox" @change="item.publicado = item.publico && item.publicado">
              {{ t('publicLabel') }}
            </label>
            <label class="flex items-center gap-2">
              <input v-model="item.publicado" type="checkbox" :disabled="!item.publico || item.estado !== 'activo'">
              {{ t('publishedLabel') }}
            </label>
            <button type="submit" class="button button-primary">{{ t('save') }}</button>
          </fieldset>
          <p v-if="item.notice" role="status">{{ t(item.notice) }}</p>
        </form>
      </li>
    </ul>

    <button v-if="error || (items.length && next !== null)" type="button"
      class="text-button" :disabled="loading" @click="load">{{ t(error ? 'retry' : 'more') }}</button>
  </section>
</template>

<style scoped>
dt { font-weight: 650; }
[aria-pressed="true"] { text-decoration-thickness: 3px; }
</style>
