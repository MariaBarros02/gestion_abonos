<script setup>
import { ref } from 'vue'

import { t } from './i18n.js'

const props = defineProps({ purpose: { type: String, required: true }, adminUrl: { type: String, required: true } })
const url = new URL(location.href)
const token = url.searchParams.get('token')
if (token) {
  url.searchParams.delete('token')
  history.replaceState(history.state, '', url)
}

const password = ref('')
const confirmation = ref('')
const busy = ref(false)
const completed = ref(false)
const error = ref('')

async function submit() {
  error.value = ''
  if (password.value !== confirmation.value) {
    error.value = 'passwordMismatch'
    return
  }
  busy.value = true
  try {
    const response = await fetch(`/api/v1/auth/token/${props.purpose}`, {
      method: 'POST',
      headers: { 'X-Abonos-Request': '1', 'Content-Type': 'application/json' },
      body: JSON.stringify({ token, clave: password.value }),
    })
    if (response.ok) {
      completed.value = true
      password.value = ''
      confirmation.value = ''
    } else if (response.status === 400 || response.status === 422) error.value = 'linkInvalid'
    else error.value = 'sessionFailed'
  } catch {
    error.value = 'sessionFailed'
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <main id="contenido" class="page-width access-panel" tabindex="-1">
    <h1>{{ t(purpose === 'activar' ? 'activateAccount' : 'resetPassword') }}</h1>
    <section class="info-panel access-card">
      <p v-if="completed" role="status">{{ t('passwordSaved') }}</p>
      <p v-else-if="!token" role="alert">{{ t('linkInvalid') }}</p>
      <form v-else class="space-y-3" @submit.prevent="submit">
        <p v-if="error" role="alert">{{ t(error) }}</p>
        <label for="new-password">{{ t('newPassword') }}</label>
        <input id="new-password" v-model="password" type="password" minlength="12" maxlength="128" required
          aria-describedby="password-length" autocomplete="new-password">
        <p id="password-length">{{ t('passwordLength') }}</p>
        <label for="confirm-password">{{ t('confirmPassword') }}</label>
        <input id="confirm-password" v-model="confirmation" type="password" minlength="12" maxlength="128" required autocomplete="new-password">
        <button class="button button-primary" type="submit" :disabled="busy">{{ t('save') }}</button>
      </form>
      <a class="text-button mt-2 inline-flex items-center" :href="adminUrl">{{ t('login') }}</a>
    </section>
  </main>
</template>
