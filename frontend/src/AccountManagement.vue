<script setup>
import { onMounted, ref } from 'vue'

import { language, t } from './i18n.js'

const emit = defineEmits(['session-ended'])
const accounts = ref([])
const next = ref(0)
const pending = ref(false)
const notice = ref('')
const documento = ref('')
const correo = ref('')
const cargo = ref('')
const rol = ref('operador')
const search = ref('')
const appliedSearch = ref('')
const selected = ref(null)
const roles = ['pastoral', 'operador', 'tecnico']
const stateOptions = {
  activo: ['activo', 'suspendido', 'desactivado'],
  suspendido: ['suspendido', 'activo', 'desactivado'],
  pendiente: ['pendiente', 'desactivado'],
  desactivado: ['desactivado'],
}
const states = { pendiente: 'pending', activo: 'active', suspendido: 'suspended', desactivado: 'disabled' }
const labels = {
  persona_no_encontrada: 'personMissing',
  cuenta_existente: 'accountExists',
  correo_no_configurado: 'mailUnavailable',
  destinatario_no_permitido: 'mailUnavailable',
  estado_no_permitido: 'invalidAccountState',
  ultimo_pastoral: 'lastPastoral',
}

async function load(reset = false) {
  pending.value = true
  if (reset) {
    next.value = 0
    appliedSearch.value = search.value
  }
  try {
    const response = await fetch(`/api/v1/admin/usuarios?offset=${next.value}&q=${encodeURIComponent(appliedSearch.value)}`)
    if (response.status === 401 || response.status === 403) emit('session-ended')
    if (!response.ok) throw new Error('users')
    const page = await response.json()
    accounts.value = reset ? page.items : [...accounts.value, ...page.items]
    next.value = page.siguiente_offset
  } catch {
    notice.value = 'failedContent'
  } finally {
    pending.value = false
  }
}

async function send(accountId = null) {
  pending.value = true
  notice.value = ''
  const payload = accountId
    ? { idioma: language.value }
    : { idioma: language.value, documento: documento.value, correo: correo.value, rol: rol.value, cargo: cargo.value || null }
  try {
    const path = accountId ? `/api/v1/admin/usuarios/${accountId}/invitacion` : '/api/v1/admin/usuarios'
    const response = await fetch(path, {
      method: 'POST',
      headers: { 'X-Abonos-Request': '1', 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
    })
    if (response.status === 401 || response.status === 403) emit('session-ended')
    if (!response.ok) {
      const result = await response.json()
      notice.value = labels[result.detail] || 'sessionFailed'
      return
    }
    notice.value = 'inviteAccepted'
    if (!accountId) {
      documento.value = correo.value = cargo.value = ''
      await load(true)
    }
  } catch {
    notice.value = 'sessionFailed'
  } finally {
    pending.value = false
  }
}

function startEdit(account) {
  selected.value = { ...account, motivo: '' }
  notice.value = ''
}

async function saveAccount() {
  pending.value = true
  notice.value = ''
  try {
    const { id, correo, cargo, rol, estado, motivo } = selected.value
    const response = await fetch(`/api/v1/admin/usuarios/${id}`, {
      method: 'PATCH',
      headers: { 'X-Abonos-Request': '1', 'Content-Type': 'application/json' },
      body: JSON.stringify({ correo, cargo: cargo || null, rol, estado: estado === 'pendiente' ? null : estado, motivo }),
    })
    if (response.status === 401 || response.status === 403) emit('session-ended')
    if (!response.ok) {
      const error = await response.json()
      notice.value = labels[error.detail] || 'sessionFailed'
      return
    }
    selected.value = null
    notice.value = 'saved'
    await load(true)
  } catch {
    notice.value = 'sessionFailed'
  } finally {
    pending.value = false
  }
}

onMounted(() => load())
</script>

<template>
  <form class="info-panel access-card space-y-3" @submit.prevent="send()">
    <div class="grid gap-4 sm:grid-cols-2">
      <div><label for="account-document">{{ t('document') }}</label>
        <input id="account-document" v-model.trim="documento" maxlength="80" required></div>
      <div><label for="account-email">{{ t('email') }}</label>
        <input id="account-email" v-model.trim="correo" type="email" maxlength="254" required></div>
      <div><label for="account-position">{{ t('position') }}</label>
        <input id="account-position" v-model.trim="cargo" maxlength="120"></div>
      <div><label for="account-role">{{ t('role') }}</label>
        <select id="account-role" v-model="rol" class="language-select">
          <option v-for="role in roles" :key="role" :value="role">{{ t(role) }}</option>
        </select></div>
    </div>
    <button class="button button-primary" type="submit" :disabled="pending">{{ t('addAccount') }}</button>
  </form>
  <form class="info-panel access-card flex flex-wrap items-end gap-3" @submit.prevent="load(true)">
    <label>{{ t('searchAccounts') }} <input v-model.trim="search" maxlength="120" type="search"></label>
    <button class="button button-primary" type="submit" :disabled="pending">{{ t('search') }}</button>
    <a class="button text-button" :href="`/api/v1/admin/usuarios/exportacion?q=${encodeURIComponent(appliedSearch)}&idioma=${language}`">{{ t('exportAccounts') }}</a>
  </form>
  <p v-if="notice" role="status">{{ t(notice) }}</p>
  <p v-if="!pending && !accounts.length">{{ t('noAdminItems') }}</p>
  <ul class="space-y-3">
    <li v-for="account in accounts" :key="account.id" class="listing-card">
      <h3>{{ account.nombre }}</h3>
      <p>{{ account.correo }} · {{ t(account.rol) }} · {{ t(states[account.estado]) }}</p>
      <p v-if="account.cargo">{{ account.cargo }}</p>
      <button class="text-button me-3" type="button" :disabled="pending" @click="startEdit(account)">{{ t('edit') }}</button>
      <button v-if="account.estado === 'pendiente'" class="text-button" type="button"
        :disabled="pending" @click="send(account.id)">{{ t('resendInvite') }}</button>
      <form v-if="selected?.id === account.id" class="access-card space-y-3" @submit.prevent="saveAccount">
        <div class="grid gap-3 sm:grid-cols-2">
          <label>{{ t('email') }} <input v-model.trim="selected.correo" type="email" required maxlength="254"></label>
          <label>{{ t('position') }} <input v-model.trim="selected.cargo" maxlength="120"></label>
          <label>{{ t('role') }} <select v-model="selected.rol" class="language-select">
            <option v-for="role in roles" :key="role" :value="role">{{ t(role) }}</option>
          </select></label>
          <label>{{ t('recordState') }} <select v-model="selected.estado" class="language-select">
            <option v-for="state in stateOptions[account.estado]" :key="state" :value="state">{{ t(states[state]) }}</option>
          </select></label>
        </div>
        <label v-if="selected.estado !== account.estado">{{ t('reason') }}
          <input v-model.trim="selected.motivo" required maxlength="1000">
        </label>
        <button class="button button-primary" type="submit" :disabled="pending">{{ t('save') }}</button>
        <button class="text-button ms-3" type="button" :disabled="pending" @click="selected = null">{{ t('cancel') }}</button>
      </form>
    </li>
  </ul>
  <button v-if="next !== null && accounts.length" class="text-button" type="button"
    :disabled="pending" @click="load()">{{ t('more') }}</button>
</template>
