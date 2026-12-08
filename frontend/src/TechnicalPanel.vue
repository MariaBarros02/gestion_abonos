<script setup>
import { onMounted, reactive, ref } from 'vue'

import CatalogManager from './CatalogManager.vue'
import PastoralInvitation from './PastoralInvitation.vue'
import { language, t } from './i18n.js'

defineProps({ dateTime: { type: Intl.DateTimeFormat, required: true } })
const emit = defineEmits(['session-ended', 'institution-changed'])
const tabs = [
  ['instance', 'instanceSettings'], ['access', 'pastoralAccess'], ['infrastructure', 'infrastructure'],
  ['backups', 'backups'],
]
const section = ref('instance')
const busy = ref(false)
const notice = ref('')
const config = reactive({ pais: 'CO', moneda: 'COP', zona_horaria: 'America/Bogota', locale: 'es-CO' })
const technicalStatus = ref(null)
const pastoral = ref(null)
const reason = ref('')
const action = ref('recuperar')
const backupItems = ref([])
const next = ref(null)
const restoreForm = ref(false)
const drill = reactive({ inicio: '', fin: '', resultado: 'exito' })
const localZone = Intl.DateTimeFormat().resolvedOptions().timeZone
const errors = {
  moneda_en_uso: 'currencyInUse', zona_en_uso: 'legacyTimeZone', zona_invalida: 'invalidTimeZone',
  configuracion_invalida: 'invalidInstance', pastoral_no_recuperable: 'noPastoralAccount',
  opcion_no_disponible: 'noPastoralAccount', correo_no_configurado: 'mailUnavailable',
  destinatario_no_permitido: 'mailUnavailable', fechas_invalidas: 'invalidTechnicalDates',
}
const states = { activo: 'active', pendiente: 'pending', suspendido: 'suspended', desactivado: 'disabled' }
const types = { diario: 'dailyBackup', semanal: 'weeklyBackup', restauracion: 'restoreDrill' }

async function call(path, method = 'GET', payload) {
  const response = await fetch(`/api/v1/tecnico/${path}`, method === 'GET' ? undefined : {
    method,
    headers: { 'X-Abonos-Request': '1', 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  })
  if (response.status === 401 || response.status === 403) emit('session-ended')
  const data = await response.json()
  if (!response.ok) throw new Error(errors[data.detail] || 'sessionFailed')
  return data
}

async function run(operation) {
  busy.value = true
  notice.value = ''
  try {
    await operation()
  } catch (error) {
    notice.value = t(error.message) ? error.message : 'sessionFailed'
  } finally {
    busy.value = false
  }
}

async function loadBackups(offset = 0) {
  const result = await call(`respaldos?offset=${offset}`)
  backupItems.value = offset ? [...backupItems.value, ...result.items] : result.items
  next.value = result.siguiente_offset
}

function select(tab) {
  section.value = tab
  return run(async () => {
    if (tab === 'instance') {
      const result = await call('instancia')
      if (result) Object.assign(config, result)
    } else if (tab === 'access') {
      pastoral.value = await call('pastoral')
      reason.value = ''
      action.value = 'recuperar'
    } else if (tab === 'infrastructure') technicalStatus.value = await call('infraestructura')
    else await loadBackups()
  })
}

function saveInstance() {
  return run(async () => {
    await call('instancia', 'PUT', { ...config, pais: config.pais.toUpperCase(), moneda: config.moneda.toUpperCase() })
    notice.value = 'saved'
    emit('institution-changed')
  })
}

function refreshPastoral() {
  return run(async () => {
    pastoral.value = await call('pastoral')
  })
}

function changePastoral() {
  return run(async () => {
    await call('pastoral', 'POST', {
      id: pastoral.value.id, accion: action.value, motivo: reason.value, idioma: language.value,
    })
    notice.value = action.value === 'recuperar' ? 'inviteAccepted' : 'saved'
    pastoral.value = await call('pastoral')
    reason.value = ''
  })
}

function saveDrill() {
  return run(async () => {
    await call('respaldos/ensayos', 'POST', {
      ...drill, inicio: new Date(drill.inicio).toISOString(), fin: new Date(drill.fin).toISOString(),
    })
    Object.assign(drill, { inicio: '', fin: '', resultado: 'exito' })
    restoreForm.value = false
    await loadBackups()
    notice.value = 'saved'
  })
}

onMounted(() => select('instance'))
</script>

<template>
  <section class="listing space-y-4" :aria-busy="busy">
    <h2>{{ t('technicalPanel') }}</h2>
    <nav class="admin-navigation" :aria-label="t('technicalPanel')">
      <button v-for="[value, label] in tabs" :key="value" type="button"
        :aria-pressed="section === value" :disabled="busy" @click="select(value)">{{ t(label) }}</button>
    </nav>
    <p v-if="notice" role="status">{{ t(notice) }}</p>
    <p v-else-if="busy" role="status">{{ t('loading') }}</p>

    <template v-if="section === 'instance'">
      <form class="info-panel access-card space-y-3" @submit.prevent="saveInstance">
        <h3 class="text-xl font-semibold">{{ t('instanceSettings') }}</h3>
        <div class="grid gap-4 sm:grid-cols-2">
          <label>{{ t('countryCode') }} <input v-model.trim="config.pais" pattern="[A-Za-z]{2}" maxlength="2" required></label>
          <label>{{ t('currencyCode') }} <input v-model.trim="config.moneda" pattern="[A-Za-z]{3}" maxlength="3" required></label>
          <label>{{ t('timezone') }} <input v-model.trim="config.zona_horaria" maxlength="80" required></label>
          <label>{{ t('regionalFormat') }} <input v-model.trim="config.locale" pattern="(es|en)(-[A-Z]{2})?" maxlength="5" required></label>
        </div>
        <button class="button button-primary" type="submit" :disabled="busy">{{ t('save') }}</button>
      </form>
      <CatalogManager type="tipos-documento" title="documentTypes" @session-ended="emit('session-ended')" />
    </template>

    <template v-else-if="section === 'access'">
      <PastoralInvitation @session-ended="emit('session-ended')" @created="refreshPastoral" />
      <section class="info-panel access-card space-y-3">
        <h3 class="text-xl font-semibold">{{ t('pastoralAccess') }}</h3>
        <p v-if="!pastoral && !busy">{{ t('noPastoralAccount') }}</p>
        <form v-else-if="pastoral" class="space-y-3" @submit.prevent="changePastoral">
          <p><strong>{{ pastoral.correo }}</strong> · {{ t(states[pastoral.estado]) }}</p>
          <label>{{ t('action') }}
            <select v-model="action" class="language-select block">
              <option value="recuperar">{{ t('recoverPastoral') }}</option>
              <option v-if="pastoral.estado !== 'desactivado'" value="desactivar">{{ t('disablePastoral') }}</option>
            </select>
          </label>
          <label>{{ t('reason') }} <textarea v-model.trim="reason" rows="3" maxlength="1000" required></textarea></label>
          <p v-if="action === 'desactivar'">{{ t('disablePastoralSessions') }}</p>
          <button class="button button-primary" type="submit" :disabled="busy">
            {{ t(action === 'recuperar' ? 'recoverPastoral' : 'disablePastoral') }}
          </button>
        </form>
      </section>
    </template>

    <section v-else-if="section === 'infrastructure'" class="info-panel access-card space-y-3">
      <h3 class="text-xl font-semibold">{{ t('infrastructure') }}</h3>
      <dl v-if="technicalStatus" class="status-grid">
        <div><dt>FastAPI</dt><dd>{{ t('operational') }}</dd></div>
        <div><dt>PostgreSQL</dt><dd>{{ t('operational') }}</dd></div>
        <div><dt>{{ t('environment') }}</dt><dd>{{ t(technicalStatus.ambiente) }}</dd></div>
        <div><dt>{{ t('httpsConfigured') }}</dt><dd>{{ t(technicalStatus.https_configurado ? 'configured' : 'notConfigured') }}</dd></div>
        <div><dt>{{ t('transactionalMail') }}</dt><dd>{{ t(technicalStatus.correo_configurado ? 'configured' : 'notConfigured') }}</dd></div>
        <div><dt>Turnstile</dt><dd>{{ t(technicalStatus.captcha_configurado ? 'configured' : 'notConfigured') }}</dd></div>
      </dl>
      <button class="text-button" type="button" :disabled="busy" @click="select('infrastructure')">{{ t('refresh') }}</button>
    </section>

    <section v-else class="info-panel access-card space-y-3">
      <h3 class="text-xl font-semibold">{{ t('backups') }}</h3>
      <dl class="status-grid">
        <div><dt>{{ t('dailyBackup') }}</dt><dd>{{ t('dailySchedule') }}</dd></div>
        <div><dt>{{ t('weeklyBackup') }}</dt><dd>{{ t('weeklySchedule') }}</dd></div>
        <div><dt>{{ t('restoreDrill') }}</dt><dd>{{ t('monthlyRestore') }}</dd></div>
      </dl>
      <ul v-if="backupItems.length" class="divide-y divide-[#dbe4de]">
        <li v-for="item in backupItems" :key="item.id" class="py-2">
          {{ t(types[item.tipo]) }} · {{ dateTime.format(new Date(item.inicio)) }} ·
          {{ t(item.resultado === 'exito' ? 'success' : 'failure') }}
          <span v-if="item.fin"> · {{ Math.round((new Date(item.fin) - new Date(item.inicio)) / 1000) }} s</span>
          <span v-if="item.bytes"> · {{ Math.round(item.bytes / 1024) }} KiB</span>
        </li>
      </ul>
      <p v-else-if="!busy">{{ t('noBackups') }}</p>
      <div class="flex flex-wrap gap-4">
        <button class="text-button" type="button" :disabled="busy" @click="restoreForm = !restoreForm">{{ t('recordRestore') }}</button>
        <button v-if="next !== null" class="text-button" type="button" :disabled="busy" @click="run(() => loadBackups(next))">{{ t('more') }}</button>
      </div>
      <form v-if="restoreForm" class="space-y-3" @submit.prevent="saveDrill">
        <div class="grid gap-4 sm:grid-cols-2">
          <label>{{ t('startedAt') }} ({{ localZone }}) <input v-model="drill.inicio" type="datetime-local" required></label>
          <label>{{ t('finishedAt') }} ({{ localZone }}) <input v-model="drill.fin" type="datetime-local" required></label>
        </div>
        <label>{{ t('result') }}
          <select v-model="drill.resultado" class="language-select block">
            <option value="exito">{{ t('success') }}</option><option value="fallo">{{ t('failure') }}</option>
          </select>
        </label>
        <button class="button button-primary" type="submit" :disabled="busy">{{ t('save') }}</button>
      </form>
    </section>
  </section>
</template>
