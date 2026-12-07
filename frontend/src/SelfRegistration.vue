<script setup>
import { computed, nextTick, onMounted, onUnmounted, reactive, ref } from 'vue'

import { language, t } from './i18n.js'

defineProps({ privacyUrl: { type: String, required: true } })
const endpoint = '/api/v1/public/registro'
const config = ref(null)
const container = ref(null)
const captcha = ref('')
const state = ref('')
const notice = ref('')
const busy = ref(false)
const minor = ref(false)
const fields = reactive({
  tipo_documento_id: '', documento: '', nombres: '', apellidos: '', nacimiento: '', genero: 'NR', telefono: '', correo: '',
  ministerio_ids: [], acepta: false, codigo: new URLSearchParams(location.hash.slice(1)).get('codigo') || '',
})
if (location.hash.startsWith('#codigo=')) history.replaceState(history.state, '', location.pathname + location.search)
const representative = reactive({ nombre: '', tipo_documento_id: '', documento: '', relacion: '', telefono: '', declaracion: '' })
const documents = computed(() => config.value?.catalogos.filter((item) => item.tipo === 'documento') || [])
const ministries = computed(() => config.value?.catalogos.filter((item) => item.tipo === 'ministerio') || [])
const errors = {
  codigo_invalido: 'codeInvalid', representante_requerido: 'needRepresentative', registro_no_disponible: 'registrationUnavailable',
  captcha_invalido: 'captchaFailed', captcha_no_disponible: 'captchaFailed', politica_actual_requerida: 'currentPolicyRequired',
  fecha_invalida: 'invalidMemberDate', catalogo_no_disponible: 'invalidMemberCatalog',
}
const inputs = [
  ['documento', 'identityNumber', 'text'], ['nombres', 'firstNames', 'text'], ['apellidos', 'lastNames', 'text'],
  ['nacimiento', 'birthDate', 'date'], ['telefono', 'phone', 'tel'], ['correo', 'email', 'email'],
]
let widget
let script
let disposed = false

function renderCaptcha() {
  if (disposed || !window.turnstile || !container.value) return
  widget = window.turnstile.render(container.value, {
    sitekey: config.value.sitio, action: 'autorregistro', language: language.value,
    callback: (token) => { captcha.value = token },
    'expired-callback': () => { captcha.value = '' },
    'error-callback': () => { captcha.value = ''; notice.value = 'captchaFailed' },
  })
}

async function load() {
  busy.value = true
  try {
    const response = await fetch(endpoint)
    if (!response.ok) throw new Error()
    config.value = await response.json()
    if (!config.value.habilitado) return
    await nextTick()
    script = document.createElement('script')
    script.src = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit'
    script.onload = renderCaptcha
    script.onerror = () => { notice.value = 'captchaFailed' }
    document.head.append(script)
  } catch {
    notice.value = 'failedContent'
  } finally {
    busy.value = false
  }
}

async function submit() {
  busy.value = true
  notice.value = ''
  try {
    const response = await fetch(endpoint, {
      method: 'POST', headers: { 'Content-Type': 'application/json', 'X-Abonos-Request': '1' },
      body: JSON.stringify({
        ...fields, telefono: fields.telefono || null, correo: fields.correo || null,
        captcha: captcha.value, politica_id: config.value.politica.id, representante: minor.value ? representative : null,
      }),
    })
    const result = await response.json()
    if (!response.ok) {
      notice.value = errors[result.detail] || 'registrationUnavailable'
      if (result.detail === 'representante_requerido' && config.value.menores_habilitados) minor.value = true
      return
    }
    state.value = result.estado
  } catch {
    notice.value = 'sessionFailed'
  } finally {
    captcha.value = ''
    if (widget !== undefined) window.turnstile.reset(widget)
    busy.value = false
  }
}

onMounted(load)
onUnmounted(() => {
  disposed = true
  if (widget !== undefined) window.turnstile.remove(widget)
  script?.remove()
})
</script>

<template>
  <main id="contenido" class="page-width access-panel access-panel-wide" tabindex="-1">
    <h1>{{ t('selfRegistration') }}</h1>
    <p v-if="notice" role="alert" class="mb-3">{{ t(notice) }}</p>
    <p v-if="state" class="info-panel" role="status">{{ t(state === 'pendiente' ? 'minorRegistrationSubmitted' : 'registrationSubmitted') }}</p>
    <p v-else-if="config && !config.habilitado" class="info-panel">{{ t('registrationClosed') }}</p>
    <form v-else-if="config?.habilitado" class="info-panel access-card space-y-3" @submit.prevent="submit">
      <div class="grid gap-3 sm:grid-cols-2">
        <label>{{ t('code') }} <input v-model.trim="fields.codigo" required minlength="32" maxlength="32" autocomplete="off"></label>
        <label>{{ t('identityType') }} <select v-model="fields.tipo_documento_id" class="language-select" required>
          <option value="" disabled>{{ t('choose') }}</option>
          <option v-for="item in documents" :key="item.id" :value="item.id">{{ item.nombre }}</option>
        </select></label>
        <label v-for="[key, name, type] in inputs" :key="key">{{ t(name) }}
          <input v-model="fields[key]" :type="type" :maxlength="key === 'correo' ? 254 : 80" :required="!['telefono','correo'].includes(key)">
        </label>
        <label>{{ t('gender') }} <select v-model="fields.genero" class="language-select">
          <option value="F">{{ t('female') }}</option><option value="M">{{ t('male') }}</option><option value="NR">{{ t('noAnswer') }}</option>
        </select></label>
      </div>
      <fieldset v-if="ministries.length">
        <legend>{{ t('ministries') }}</legend>
        <label v-for="item in ministries" :key="item.id" class="me-3">
          <input v-model="fields.ministerio_ids" type="checkbox" class="w-auto! min-h-0!" :value="item.id"> {{ item.nombre }}
        </label>
      </fieldset>
      <label v-if="config.menores_habilitados"><input v-model="minor" type="checkbox" class="w-auto! min-h-0!"> {{ t('registerMinor') }}</label>
      <fieldset v-if="minor" class="grid gap-3 sm:grid-cols-2">
        <legend>{{ t('representative') }}</legend>
        <label>{{ t('catalogName') }} <input v-model.trim="representative.nombre" maxlength="180" required></label>
        <label>{{ t('representativeType') }} <select v-model="representative.tipo_documento_id" required class="language-select">
          <option value="" disabled>{{ t('choose') }}</option>
          <option v-for="item in documents" :key="item.id" :value="item.id">{{ item.nombre }}</option>
        </select></label>
        <label>{{ t('representativeNumber') }} <input v-model.trim="representative.documento" maxlength="80" required></label>
        <label>{{ t('representativePhone') }} <input v-model.trim="representative.telefono" type="tel" maxlength="80" required></label>
        <label>{{ t('relation') }} <select v-model="representative.relacion" required class="language-select">
          <option value="" disabled>{{ t('choose') }}</option>
          <option value="padre">{{ t('father') }}</option><option value="madre">{{ t('mother') }}</option>
          <option value="tutor">{{ t('guardian') }}</option><option value="representante_legal">{{ t('legalRepresentative') }}</option>
        </select></label>
        <label>{{ t('declaration') }} <textarea v-model.trim="representative.declaracion" maxlength="2000" required rows="2"></textarea></label>
      </fieldset>
      <label><input v-model="fields.acepta" type="checkbox" required class="w-auto! min-h-0!"> {{ t('acceptPrivacy') }}
        <a class="text-button" :href="privacyUrl" target="_blank" rel="noopener">{{ t('privacy') }} {{ config.politica.version }}</a>
      </label>
      <div ref="container"></div>
      <button class="button button-primary" type="submit" :disabled="busy || !captcha">{{ t('submitRegistration') }}</button>
    </form>
  </main>
</template>
