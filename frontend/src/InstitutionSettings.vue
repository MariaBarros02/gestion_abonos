<script setup>
import { onMounted, reactive, ref } from 'vue'

import CatalogManager from './CatalogManager.vue'
import { t } from './i18n.js'

const emit = defineEmits(['session-ended', 'institution-changed'])
const details = reactive({ nombre: '', direccion: '', correo: '', telefono: '', color_principal: '', color_secundario: '' })
const hours = ref('')
const logo = ref(null)
const logoInput = ref(null)
const uploadedLogo = ref(false)
const busy = ref(false)
const loaded = ref(false)
const notice = ref('')
const catalogs = [
  ['ministerios', 'ministries'], ['categorias', 'categories'], ['medios-pago', 'paymentMethods'],
]

async function load() {
  busy.value = true
  notice.value = ''
  try {
    const response = await fetch('/api/v1/public/iglesia')
    if (!response.ok) throw new Error()
    const data = await response.json()
    if (data) {
      for (const field of Object.keys(details)) details[field] = data[field] || ''
      hours.value = data.horarios.join('\n')
      uploadedLogo.value = Boolean(data.logo_url)
    }
    loaded.value = true
  } catch {
    notice.value = 'failedContent'
  } finally {
    busy.value = false
  }
}

async function send(path, body) {
  const response = await fetch('/api/v1/admin/institucion' + path, {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json', 'X-Abonos-Request': '1' },
    body: JSON.stringify(body),
  })
  if (response.status === 401 || response.status === 403) emit('session-ended')
  if (response.status === 422) throw new Error(path ? 'invalidLogo' : 'invalidInstitution')
  if (response.status === 409) throw new Error('saveInstitutionFirst')
  if (!response.ok) throw new Error('sessionFailed')
}

async function run(operation) {
  busy.value = true
  notice.value = ''
  try {
    await operation()
    notice.value = 'saved'
    emit('institution-changed')
  } catch (error) {
    notice.value = ['invalidLogo', 'invalidInstitution', 'saveInstitutionFirst'].includes(error.message) ? error.message : 'sessionFailed'
  } finally {
    busy.value = false
  }
}

function save() {
  const optional = Object.fromEntries(Object.entries(details).map(([name, value]) => [name, value || null]))
  return run(() => send('', { ...optional, horarios: hours.value.split('\n').map((line) => line.trim()).filter(Boolean) }))
}

function saveLogo(remove = false) {
  return run(async () => {
    const file = logo.value
    if (!remove && (!file || file.size > 500_000)) throw new Error('invalidLogo')
    let datos = null
    if (!remove) {
      datos = await new Promise((resolve, reject) => {
        const reader = new FileReader()
        reader.onload = () => resolve(reader.result.split(',')[1])
        reader.onerror = reject
        reader.readAsDataURL(file)
      })
    }
    await send('/logo', { datos })
    uploadedLogo.value = !remove
    logoInput.value.value = ''
    logo.value = null
  })
}

onMounted(load)
</script>

<template>
  <div class="space-y-4">
    <p v-if="notice" role="status">{{ t(notice) }}</p>
    <button v-if="!loaded && !busy" class="text-button" type="button" @click="load">{{ t('retry') }}</button>
    <template v-if="loaded">
      <form class="info-panel access-card space-y-3" @submit.prevent="save">
        <div class="grid gap-3 sm:grid-cols-2">
          <label>{{ t('institutionName') }} <input v-model.trim="details.nombre" required maxlength="160"></label>
          <label>{{ t('address') }} <input v-model.trim="details.direccion" maxlength="254"></label>
          <label>{{ t('email') }} <input v-model.trim="details.correo" type="email" maxlength="254"></label>
          <label>{{ t('phone') }} <input v-model.trim="details.telefono" type="tel" maxlength="254"></label>
          <label>{{ t('primaryColor') }} <input v-model.trim="details.color_principal" placeholder="#123A34" maxlength="7" pattern="#[a-fA-F0-9]{6}"></label>
          <label>{{ t('secondaryColor') }} <input v-model.trim="details.color_secundario" placeholder="#267E68" maxlength="7" pattern="#[a-fA-F0-9]{6}"></label>
        </div>
        <label>{{ t('oneSchedulePerLine') }} <textarea v-model="hours" rows="3" maxlength="4020"></textarea></label>
        <button class="button button-primary" type="submit" :disabled="busy">{{ t('save') }}</button>
      </form>
      <form class="info-panel access-card space-y-3" @submit.prevent="saveLogo()">
        <label>{{ t('institutionLogo') }}
          <input ref="logoInput" type="file" accept="image/png,image/jpeg,image/webp" @change="logo = $event.target.files[0] || null">
        </label>
        <button class="button button-primary" type="submit" :disabled="busy || !logo">{{ t('saveLogo') }}</button>
        <button v-if="uploadedLogo" class="text-button ms-3" type="button" :disabled="busy" @click="saveLogo(true)">{{ t('removeLogo') }}</button>
      </form>
    </template>
    <CatalogManager v-for="[type, title] in catalogs" :key="type" :type="type" :title="title"
      @session-ended="emit('session-ended')" />
  </div>
</template>
