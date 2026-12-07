<script setup>
import { nextTick, onMounted, reactive, ref } from 'vue'

import { t } from './i18n.js'

defineProps({ dateTime: { type: Intl.DateTimeFormat, required: true } })
const emit = defineEmits(['session-ended'])
const endpoint = '/api/v1/admin/codigos'
const busy = ref(false)
const notice = ref('')
const events = ref([])
const items = ref([])
const offset = ref(0)
const draft = reactive({ evento_id: '', inicio: '', fin: '', limite: '' })
const generated = ref(null)
const canvas = ref(null)
const revoke = ref(null)
const reason = ref('')
const zone = Intl.DateTimeFormat().resolvedOptions().timeZone

async function request(url, method = 'GET', data) {
  const response = await fetch(url, method === 'GET' ? undefined : {
    method, headers: { 'Content-Type': 'application/json', 'X-Abonos-Request': '1' }, body: JSON.stringify(data),
  })
  if (response.status === 401 || response.status === 403) emit('session-ended')
  if (response.status === 204) return null
  if (response.status === 422) throw new Error('invalidTechnicalDates')
  if (!response.ok) throw new Error('sessionFailed')
  return response.json()
}

async function load(reset = false) {
  const page = await request(`${endpoint}?offset=${reset ? 0 : offset.value}`)
  items.value = reset ? page.items : [...items.value, ...page.items]
  offset.value = page.siguiente_offset
}

async function run(operation) {
  busy.value = true
  notice.value = ''
  try {
    await operation()
  } catch (error) {
    notice.value = error.message === 'invalidTechnicalDates' ? error.message : 'sessionFailed'
  } finally {
    busy.value = false
  }
}

function create() {
  return run(async () => {
    const { inicio, fin, limite, evento_id } = draft
    generated.value = await request(endpoint, 'POST', {
      inicio: new Date(inicio).toISOString(), fin: new Date(fin).toISOString(), limite: limite || null, evento_id: evento_id || null,
    })
    await nextTick()
    if (canvas.value) {
      const { default: qr } = await import('qrcode')
      if (canvas.value) await qr.toCanvas(canvas.value, generated.value.enlace, { width: 224 })
    }
    await load(true)
  })
}

function revokeCode() {
  return run(async () => {
    await request(`${endpoint}/${revoke.value}/revocacion`, 'PATCH', { motivo: reason.value })
    if (generated.value?.id === revoke.value) generated.value = null
    revoke.value = null
    reason.value = ''
    await load(true)
    notice.value = 'saved'
  })
}

onMounted(() => run(async () => {
  const [choices] = await Promise.all([request(endpoint + '/eventos'), load(true)])
  events.value = choices
}))
</script>

<template>
  <div class="space-y-4" :aria-busy="busy">
    <p v-if="notice" role="status">{{ t(notice) }}</p>
    <form class="info-panel access-card space-y-3" @submit.prevent="create">
      <div class="grid gap-3 sm:grid-cols-2">
        <label>{{ t('codePurpose') }} <select v-model="draft.evento_id" class="language-select">
          <option value="">{{ t('selfRegistration') }}</option>
          <option v-for="event in events" :key="event.id" :value="event.id">{{ event.nombre }}</option>
        </select></label>
        <label>{{ t('codeLimit') }} <input v-model="draft.limite" type="number" min="1" max="2147483647"></label>
        <label>{{ t('startedAt') }} ({{ zone }}) <input v-model="draft.inicio" type="datetime-local" required></label>
        <label>{{ t('finishedAt') }} ({{ zone }}) <input v-model="draft.fin" type="datetime-local" required></label>
      </div>
      <button class="button button-primary" type="submit" :disabled="busy">{{ t('createCode') }}</button>
    </form>
    <div v-if="generated" class="info-panel access-card space-y-3">
      <p>{{ t('saveCodePrompt') }}</p>
      <label>{{ t('code') }} <input :value="generated.codigo" readonly @focus="$event.target.select()"></label>
      <label v-if="generated.enlace">{{ t('shareLink') }} <input :value="generated.enlace" readonly @focus="$event.target.select()"></label>
      <canvas v-if="generated.enlace" ref="canvas" role="img" :aria-label="t('codeQr')"></canvas>
    </div>
    <p v-if="!busy && !items.length">{{ t('noAdminItems') }}</p>
    <ul class="space-y-3">
      <li v-for="item in items" :key="item.id" class="listing-card">
        <h3>{{ item.evento || t('selfRegistration') }} #{{ item.id }}</h3>
        <p>{{ dateTime.format(new Date(item.inicio)) }} · {{ dateTime.format(new Date(item.fin)) }}</p>
        <p>{{ t('codeUses') }} {{ item.usos }}<span v-if="item.limite"> / {{ item.limite }}</span></p>
        <p v-if="item.revocado">{{ t('disabled') }} · {{ dateTime.format(new Date(item.revocado)) }}</p>
        <button v-else type="button" class="text-button" :disabled="busy" @click="revoke = item.id; reason = ''">{{ t('revokeCode') }}</button>
        <form v-if="revoke === item.id" class="access-card space-y-3" @submit.prevent="revokeCode">
          <label>{{ t('reason') }} <input v-model.trim="reason" maxlength="1000" required></label>
          <button class="button button-primary" type="submit" :disabled="busy">{{ t('revokeCode') }}</button>
          <button class="text-button ms-3" type="button" :disabled="busy" @click="revoke = null">{{ t('cancel') }}</button>
        </form>
      </li>
    </ul>
    <button v-if="items.length && offset !== null" type="button" class="text-button" :disabled="busy" @click="run(() => load())">{{ t('more') }}</button>
  </div>
</template>
