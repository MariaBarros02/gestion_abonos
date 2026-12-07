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
const states = { pendiente: 'pending', activo: 'active', suspendido: 'suspended', desactivado: 'disabled' }
const labels = {
  persona_no_encontrada: 'personMissing',
  cuenta_existente: 'accountExists',
  correo_no_configurado: 'mailUnavailable',
  destinatario_no_permitido: 'mailUnavailable',
}

async function load(reset = false) {
  pending.value = true
  if (reset) next.value = 0
  try {
    const response = await fetch(`/api/v1/admin/usuarios?offset=${next.value}`)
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
          <option v-for="role in ['pastoral', 'operador', 'tecnico']" :key="role" :value="role">{{ t(role) }}</option>
        </select></div>
    </div>
    <button class="button button-primary" type="submit" :disabled="pending">{{ t('addAccount') }}</button>
  </form>
  <p v-if="notice" role="status">{{ t(notice) }}</p>
  <ul class="space-y-3">
    <li v-for="account in accounts" :key="account.id" class="listing-card">
      <h3>{{ account.nombre }}</h3>
      <p>{{ account.correo }} · {{ t(account.rol) }} · {{ t(states[account.estado]) }}</p>
      <button v-if="account.estado === 'pendiente'" class="text-button" type="button"
        :disabled="pending" @click="send(account.id)">{{ t('resendInvite') }}</button>
    </li>
  </ul>
  <button v-if="next !== null && accounts.length" class="text-button" type="button"
    :disabled="pending" @click="load()">{{ t('more') }}</button>
</template>
