<script setup>
import { onMounted, ref } from 'vue'

import MinorAuthorization from './MinorAuthorization.vue'
import MembersPanel from './MembersPanel.vue'
import PastoralPanel from './PastoralPanel.vue'
import TechnicalPanel from './TechnicalPanel.vue'
import { language, t } from './i18n.js'

const emit = defineEmits(['institution-changed'])

defineProps({ dateTime: { type: Intl.DateTimeFormat, required: true } })

const session = ref(null)
const email = ref('')
const password = ref('')
const busy = ref(true)
const error = ref('')
const recovery = ref(false)
const recoverySent = ref(false)
const changingPassword = ref(false)
const changeComplete = ref(false)
const currentPassword = ref('')
const newPassword = ref('')

const headers = { 'X-Abonos-Request': '1' }

async function loadSession() {
  const response = await fetch('/api/v1/auth/sesion')
  if (response.ok) session.value = await response.json()
  else if (response.status === 401) session.value = null
  else throw new Error('session')
}

async function signIn() {
  changeComplete.value = false
  busy.value = true
  error.value = ''
  try {
    const response = await fetch('/api/v1/auth/login', {
      method: 'POST',
      headers: { ...headers, 'Content-Type': 'application/json' },
      body: JSON.stringify({ correo: email.value, clave: password.value }),
    })
    if (response.status === 401 || response.status === 422) error.value = 'loginFailed'
    else if (response.ok) await loadSession()
    else throw new Error('login')
  } catch {
    error.value = 'sessionFailed'
  } finally {
    password.value = ''
    busy.value = false
  }
}

async function requestReset() {
  busy.value = true
  error.value = ''
  recoverySent.value = false
  try {
    const response = await fetch('/api/v1/auth/solicitar-recuperacion', {
      method: 'POST',
      headers: { ...headers, 'Content-Type': 'application/json' },
      body: JSON.stringify({ correo: email.value, idioma: language.value }),
    })
    if (!response.ok) throw new Error('recovery')
    recoverySent.value = true
  } catch {
    error.value = 'sessionFailed'
  } finally {
    busy.value = false
  }
}

async function changePassword() {
  busy.value = true
  error.value = ''
  try {
    const response = await fetch('/api/v1/auth/cambiar-clave', {
      method: 'POST',
      headers: { ...headers, 'Content-Type': 'application/json' },
      body: JSON.stringify({ actual: currentPassword.value, nueva: newPassword.value }),
    })
    if (response.status === 400 || response.status === 422) error.value = 'invalidPassword'
    else if (response.status === 401) session.value = null
    else if (response.ok) {
      session.value = null
      changeComplete.value = true
      changingPassword.value = false
    } else throw new Error('password')
  } catch {
    error.value = 'sessionFailed'
  } finally {
    currentPassword.value = ''
    newPassword.value = ''
    busy.value = false
  }
}

async function signOut() {
  busy.value = true
  error.value = ''
  try {
    const response = await fetch('/api/v1/auth/logout', { method: 'POST', headers })
    if (!response.ok) throw new Error('logout')
    session.value = null
  } catch {
    error.value = 'sessionFailed'
  } finally {
    busy.value = false
  }
}

onMounted(async () => {
  try {
    await loadSession()
  } catch {
    error.value = 'sessionFailed'
  } finally {
    busy.value = false
  }
})
</script>

<template>
  <main id="contenido" class="page-width access-panel" :class="{ 'access-panel-wide': session }" tabindex="-1">
    <h1>{{ t('admin') }}</h1>
    <div class="info-panel access-card">
      <p v-if="changeComplete" role="status" class="mb-3">{{ t('passwordSaved') }}</p>
      <p v-if="error" role="alert" class="mb-3">{{ t(error) }}</p>
      <div v-if="session" class="space-y-3">
        <p>{{ t('signedIn') }} · {{ t(session.rol) }}</p>
        <p class="font-semibold">{{ session.nombre }}</p>
        <div class="flex flex-wrap gap-4">
          <button type="button" class="button button-primary" :disabled="busy" @click="signOut">
            {{ t('logout') }}
          </button>
          <button type="button" class="text-button" :disabled="busy" @click="changingPassword = !changingPassword">
            {{ t('changePassword') }}
          </button>
        </div>
        <form v-if="changingPassword" class="space-y-3" @submit.prevent="changePassword">
          <label for="account-current-password">{{ t('currentPassword') }}</label>
          <input id="account-current-password" v-model="currentPassword" type="password" autocomplete="current-password" maxlength="128" required>
          <label for="account-new-password">{{ t('newPassword') }}</label>
          <input id="account-new-password" v-model="newPassword" type="password" autocomplete="new-password" minlength="12" maxlength="128" required>
          <button class="button button-primary" type="submit" :disabled="busy">{{ t('save') }}</button>
        </form>
      </div>
      <form v-else-if="recovery" class="space-y-3" @submit.prevent="requestReset">
        <label for="recovery-email">{{ t('email') }}</label>
        <input id="recovery-email" v-model="email" type="email" autocomplete="email" required maxlength="254">
        <button type="submit" class="button button-primary" :disabled="busy">{{ t('sendReset') }}</button>
        <p v-if="recoverySent" role="status">{{ t('resetAccepted') }}</p>
        <button type="button" class="text-button" @click="recovery = false; error = ''">{{ t('login') }}</button>
      </form>
      <form v-else class="space-y-3" @submit.prevent="signIn">
        <label for="email">{{ t('email') }}</label>
        <input id="email" v-model="email" type="email" autocomplete="username" required maxlength="254">
        <label for="password">{{ t('password') }}</label>
        <input id="password" v-model="password" type="password" autocomplete="current-password" required maxlength="128">
        <button type="submit" class="button button-primary" :disabled="busy">
          {{ busy ? t('loading') : t('login') }}
        </button>
        <button type="button" class="text-button ms-3" @click="recovery = true; recoverySent = false; error = ''">
          {{ t('forgotPassword') }}
        </button>
      </form>
    </div>
    <MembersPanel v-if="session && session.rol !== 'tecnico'" :pastoral="session.rol === 'pastoral'" @session-ended="session = null" />
    <MinorAuthorization v-if="session && session.rol !== 'tecnico'" :date-time="dateTime"
      :can-review-retention="session.rol === 'pastoral'" @session-ended="session = null" />
    <TechnicalPanel v-if="session?.rol === 'tecnico'" :date-time="dateTime" @session-ended="session = null"
      @institution-changed="emit('institution-changed')" />
    <PastoralPanel v-if="session?.rol === 'pastoral'" :account-id="session.id" :date-time="dateTime" @session-ended="session = null"
      @institution-changed="emit('institution-changed')" />
  </main>
</template>
