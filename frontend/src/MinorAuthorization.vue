<script setup>
import { onMounted, reactive, ref } from 'vue'

import { t } from './i18n.js'

defineProps({ dateTime: { type: Intl.DateTimeFormat, required: true }, canReviewRetention: Boolean })
const emit = defineEmits(['session-ended'])
const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
const blank = () => ({
  documento: '', tipo_documento_id: '', nombres: '', apellidos: '', nacimiento: '', genero: 'NR',
  politica_id: '', autorizada: '', medio: 'presencial', representante_nombre: '', representante_tipo_id: '',
  representante_documento: '', representante_relacion: 'madre', representante_telefono: '', declaracion: '',
})
const data = reactive(blank())
const review = reactive({
  resultado: 'aprobado', tipo_evidencia: 'registro_civil', evidencia: '',
  constancia_escucha: '', motivo_rechazo: '', comprobada_representacion: false, comprobada_autorizacion: false,
})
const documentTypes = ref([])
const policies = ref([])
const items = ref([])
const offset = ref(0)
const selected = ref(null)
const editing = ref(false)
const loading = ref(false)
const feedback = ref('')
const showRetention = ref(false)
const retention = ref([])
const fields = [
  ['nombres', 'firstNames', 'text'], ['apellidos', 'lastNames', 'text'],
  ['documento', 'minorDocument', 'text'], ['nacimiento', 'birthDate', 'date'],
  ['representante_nombre', 'representative', 'text'], ['representante_documento', 'representativeNumber', 'text'],
  ['representante_telefono', 'representativePhone', 'tel'],
]
const relations = [
  ['madre', 'mother'], ['padre', 'father'], ['tutor', 'guardian'], ['representante_legal', 'legalRepresentative'],
]
const relationLabel = Object.fromEntries(relations)
const errors = {
  autorizacion_menores_pendiente: 'authorizationGate',
  edad_o_fecha_invalida: 'invalidMinorDate',
  tipo_o_politica_invalida: 'invalidMinorPolicy',
  documento_no_disponible: 'minorDocumentUnavailable',
  no_pendiente: 'minorAlreadyReviewed',
  evidencia_incompleta: 'evidenceIncomplete',
}

async function call(path, body) {
  const options = body ? {
    method: 'POST',
    headers: { 'X-Abonos-Request': '1', 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  } : undefined
  const response = await fetch(`/api/v1/admin/menores/${path}`, options)
  const result = await response.json()
  if (response.status === 401 || response.status === 403) emit('session-ended')
  if (!response.ok) throw new Error(errors[result.detail] || 'sessionFailed')
  return result
}

async function list(reset = true) {
  const page = await call(`solicitudes?offset=${reset ? 0 : offset.value}`)
  items.value = reset ? page.items : [...items.value, ...page.items]
  offset.value = page.siguiente_offset
}

async function run(action) {
  loading.value = true
  feedback.value = ''
  try {
    await action()
  } catch (error) {
    feedback.value = t(error.message) ? error.message : 'sessionFailed'
  } finally {
    loading.value = false
  }
}

function select(item) {
  selected.value = item
  Object.assign(review, {
    resultado: 'aprobado', tipo_evidencia: ['madre', 'padre'].includes(item.representante_relacion)
      ? 'registro_civil' : 'acreditacion_representacion', evidencia: '', constancia_escucha: '',
    motivo_rechazo: '', comprobada_representacion: false, comprobada_autorizacion: false,
  })
}

function register() {
  return run(async () => {
    await call('solicitudes', { ...data, autorizada: new Date(data.autorizada).toISOString() })
    Object.assign(data, blank())
    editing.value = false
    await list()
    feedback.value = 'saved'
  })
}

function validate() {
  return run(async () => {
    await call(`solicitudes/${selected.value.id}/validacion`, {
      ...review, motivo_rechazo: review.resultado === 'rechazado' ? review.motivo_rechazo : null,
    })
    selected.value = null
    await list()
    feedback.value = 'saved'
  })
}

onMounted(() => run(async () => {
  await list()
  const [documents, versions] = await Promise.all([call('tipos-documento'), call('politicas')])
  documentTypes.value = documents
  policies.value = versions
}))
</script>

<template>
  <section class="listing space-y-4" :aria-busy="loading">
    <h2>{{ t('minorAuthorization') }}</h2>
    <p v-if="feedback" role="status">{{ t(feedback) }}</p>
    <div class="flex flex-wrap gap-4">
      <button class="text-button" type="button" :disabled="loading || !policies.length || !documentTypes.length"
        @click="editing = !editing">{{ t('minorIntake') }}</button>
      <button v-if="canReviewRetention" class="text-button" type="button" :disabled="loading"
        @click="run(async () => { retention = await call('retencion'); showRetention = !showRetention })">{{ t('retentionPreview') }}</button>
    </div>

    <div v-if="showRetention" class="listing-card">
      <h3>{{ t('retentionPreview') }}</h3>
      <p v-if="!retention.length">{{ t('noAdminItems') }}</p>
      <ul v-else>
        <li v-for="item in retention" :key="item.solicitud_id">
          #{{ item.solicitud_id }} · {{ item.vence }} · {{ t(item.requiere_revision_financiera ? 'financialHold' : 'pending') }}
        </li>
      </ul>
    </div>

    <form v-if="editing" class="info-panel access-card space-y-3" @submit.prevent="register">
      <div class="grid gap-4 sm:grid-cols-2">
        <label v-for="[key, label, type] in fields" :key="key">{{ t(label) }}
          <input v-model.trim="data[key]" :type="type" maxlength="160" required>
        </label>
        <label v-for="[key, label] in [['tipo_documento_id', 'minorDocumentType'], ['representante_tipo_id', 'representativeType']]" :key="key">
          {{ t(label) }} <select v-model.number="data[key]" class="language-select block" required>
            <option disabled value="">{{ t('choose') }}</option>
            <option v-for="type in documentTypes" :key="type.id" :value="type.id">{{ type.nombre }}</option>
          </select>
        </label>
        <label>{{ t('gender') }}
          <select v-model="data.genero" class="language-select block">
            <option value="F">{{ t('female') }}</option><option value="M">{{ t('male') }}</option><option value="NR">{{ t('noAnswer') }}</option>
          </select>
        </label>
        <label>{{ t('relation') }}
          <select v-model="data.representante_relacion" class="language-select block">
            <option v-for="[key, label] in relations" :key="key" :value="key">{{ t(label) }}</option>
          </select>
        </label>
        <label>{{ t('policyVersion') }}
          <select v-model.number="data.politica_id" class="language-select block" required>
            <option disabled value="">{{ t('choose') }}</option>
            <option v-for="policy in policies" :key="policy.id" :value="policy.id">{{ policy.version }}</option>
          </select>
        </label>
        <label>{{ t('authorizationDate') }} ({{ zone }})
          <input v-model="data.autorizada" type="datetime-local" required>
        </label>
        <label>{{ t('method') }}
          <select v-model="data.medio" class="language-select block">
            <option value="presencial">{{ t('inPerson') }}</option>
            <option value="declaracion_digital">{{ t('digital') }}</option>
          </select>
        </label>
      </div>
      <label>{{ t('declaration') }} <textarea v-model.trim="data.declaracion" maxlength="4000" required rows="3"></textarea></label>
      <button class="button button-primary" type="submit" :disabled="loading">{{ t('save') }}</button>
    </form>

    <ul v-if="items.length" class="space-y-3">
      <li v-for="item in items" :key="item.id" class="listing-card">
        <h3>{{ item.nombre }} · {{ item.edad }}</h3>
        <p>{{ t('representative') }} · {{ item.representante }} ({{ t(relationLabel[item.representante_relacion]) }})</p>
        <p>{{ t('authorizationDate') }} · {{ dateTime.format(new Date(item.autorizada)) }}</p>
        <p v-if="item.ultimo_resultado === 'rechazado'">{{ t('rejected') }}</p>
        <button v-else type="button" class="text-button" :disabled="loading" @click="select(item)">{{ t('reviewMinor') }}</button>
      </li>
    </ul>
    <p v-else-if="!loading">{{ t('noAdminItems') }}</p>
    <button v-if="items.length && offset !== null" type="button" class="text-button" :disabled="loading"
      @click="run(() => list(false))">{{ t('more') }}</button>

    <form v-if="selected" class="info-panel access-card space-y-3" @submit.prevent="validate">
      <h3>{{ t('reviewMinor') }} · {{ selected.nombre }}</h3>
      <label>{{ t('result') }}
        <select v-model="review.resultado" class="language-select block">
          <option value="aprobado">{{ t('approveActivate') }}</option><option value="rechazado">{{ t('reject') }}</option>
        </select>
      </label>
      <label>{{ t('evidenceType') }}
        <select v-model="review.tipo_evidencia" class="language-select block">
          <option value="registro_civil">{{ t('civilRegistry') }}</option>
          <option value="acreditacion_representacion">{{ t('legalProof') }}</option>
          <option v-if="review.resultado === 'rechazado'" value="sin_evidencia">{{ t('noEvidence') }}</option>
        </select>
      </label>
      <label>{{ t('evidenceText') }} <textarea v-model.trim="review.evidencia" maxlength="4000" required rows="3"></textarea></label>
      <label>{{ t('minorHeard') }} <textarea v-model.trim="review.constancia_escucha" maxlength="4000" required rows="3"></textarea></label>
      <label v-if="review.resultado === 'rechazado'">{{ t('rejectionReason') }}
        <textarea v-model.trim="review.motivo_rechazo" maxlength="4000" required rows="3"></textarea>
      </label>
      <label class="flex! items-center gap-2"><input v-model="review.comprobada_representacion" type="checkbox"
          class="w-auto! min-h-0!" :required="review.resultado === 'aprobado'"> {{ t('verifiedRepresentative') }}</label>
      <label class="flex! items-center gap-2"><input v-model="review.comprobada_autorizacion" type="checkbox"
          class="w-auto! min-h-0!" :required="review.resultado === 'aprobado'"> {{ t('verifiedConsent') }}</label>
      <button class="button button-primary" type="submit" :disabled="loading">{{ t('save') }}</button>
    </form>
  </section>
</template>
