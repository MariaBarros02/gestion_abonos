<script setup>
import { onMounted, reactive, ref } from 'vue'

import { language, t } from './i18n.js'

const emit = defineEmits(['session-ended', 'created'])
const endpoint = '/api/v1/tecnico/pastoral'
const form = reactive({ documento: '', correo: '', cargo: '' })
const emptyPerson = () => ({ tipo_documento_id: '', nombres: '', apellidos: '', nacimiento: '', genero: 'NR' })
const person = reactive(emptyPerson())
const useExisting = ref(false)
const types = ref([])
const pending = ref([])
const next = ref(null)
const busy = ref(false)
const ready = ref(false)
const notice = ref('')
const errors = {
  persona_no_encontrada: 'personMissing',
  cuenta_existente: 'accountExists',
  fecha_nacimiento_invalida: 'invalidBirthDate',
  tipo_documento_inactivo: 'activeDocumentRequired',
  persona_ya_registrada: 'useRegisteredPerson',
  cuenta_no_disponible: 'invitationUnavailable',
  correo_no_configurado: 'mailUnavailable',
  destinatario_no_permitido: 'mailUnavailable',
}

async function request(url, payload) {
  const options = payload && {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-Abonos-Request': '1' },
    body: JSON.stringify(payload),
  }
  const response = await fetch(url, options)
  if (response.status === 401) emit('session-ended')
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
    notice.value = Object.values(errors).includes(error.message) ? error.message : 'sessionFailed'
  } finally {
    busy.value = false
  }
}

async function loadPending(offset = 0) {
  const result = await request(`${endpoint}/invitaciones?offset=${offset}`)
  pending.value = offset ? [...pending.value, ...result.items] : result.items
  next.value = result.siguiente_offset
}

function load() {
  return run(async () => {
    const [catalog] = await Promise.all([request('/api/v1/admin/catalogos/tipos-documento'), loadPending()])
    types.value = catalog.filter((type) => type.activo)
    ready.value = true
  })
}

function invite() {
  return run(async () => {
    await request(`${endpoint}/cuentas`, { ...form, idioma: language.value, persona: useExisting.value ? null : { ...person } })
    Object.assign(form, { documento: '', correo: '', cargo: '' })
    Object.assign(person, emptyPerson())
    emit('created')
    await loadPending()
    notice.value = 'inviteAccepted'
  })
}

function resend(id) {
  return run(async () => {
    await request(`${endpoint}/${id}/invitacion`, { idioma: language.value })
    notice.value = 'inviteAccepted'
  })
}

onMounted(load)
</script>

<template>
  <section class="info-panel access-card space-y-4" :aria-busy="busy">
    <h3>{{ t('createPastoral') }}</h3>
    <p v-if="notice" role="status">{{ t(notice) }}</p>
    <p v-else-if="busy" role="status">{{ t('loading') }}</p>
    <button v-if="!ready && !busy" type="button" class="text-button" @click="load">{{ t('retry') }}</button>
    <form v-if="ready" class="space-y-3" @submit.prevent="invite">
      <label>
        <input v-model="useExisting" class="w-auto! min-h-0!" type="checkbox"> {{ t('useExistingPerson') }}
      </label>
      <div v-if="!useExisting" class="grid gap-3 sm:grid-cols-2">
        <label>{{ t('firstNames') }} <input v-model.trim="person.nombres" maxlength="80" required></label>
        <label>{{ t('lastNames') }} <input v-model.trim="person.apellidos" maxlength="80" required></label>
        <label>{{ t('birthDate') }} <input v-model="person.nacimiento" type="date" required></label>
        <div>
          <label for="pastoral-gender">{{ t('gender') }}</label>
          <select id="pastoral-gender" v-model="person.genero" class="language-select">
            <option value="F">{{ t('female') }}</option>
            <option value="M">{{ t('male') }}</option>
            <option value="NR">{{ t('noAnswer') }}</option>
          </select>
        </div>
        <div>
          <label for="pastoral-document-type">{{ t('identityType') }}</label>
          <select id="pastoral-document-type" v-model="person.tipo_documento_id" class="language-select" required>
            <option value="" disabled>{{ t('choose') }}</option>
            <option v-for="type in types" :key="type.id" :value="type.id">{{ type.nombre }}</option>
          </select>
        </div>
      </div>
      <p v-if="!useExisting && !types.length">{{ t('activeDocumentRequired') }}</p>
      <div class="grid gap-3 sm:grid-cols-2">
        <label>{{ t('identityNumber') }} <input v-model.trim="form.documento" maxlength="80" required></label>
        <label>{{ t('email') }} <input v-model.trim="form.correo" type="email" maxlength="254" required></label>
        <label>{{ t('position') }} <input v-model.trim="form.cargo" maxlength="120"></label>
      </div>
      <button type="submit" class="button button-primary" :disabled="busy || (!useExisting && !types.length)">
        {{ t('sendInvitation') }}
      </button>
    </form>
    <div v-if="pending.length">
      <h4 class="font-semibold">{{ t('pendingPastoralInvitations') }}</h4>
      <ul class="divide-y divide-[#dbe4de]">
        <li v-for="account in pending" :key="account.id" class="flex flex-wrap items-center justify-between gap-2 py-1">
          <span>{{ account.correo }}</span>
          <button type="button" class="text-button" :disabled="busy" @click="resend(account.id)">{{ t('resendInvite') }}</button>
        </li>
      </ul>
      <button v-if="next !== null" type="button" class="text-button" :disabled="busy" @click="run(() => loadPending(next))">
        {{ t('more') }}
      </button>
    </div>
  </section>
</template>
