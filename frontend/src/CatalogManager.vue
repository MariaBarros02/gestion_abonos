<script setup>
import { onMounted, ref } from 'vue'

import { t } from './i18n.js'

const props = defineProps({ type: { type: String, required: true }, title: { type: String, required: true } })
const emit = defineEmits(['session-ended'])
const items = ref([])
const busy = ref(false)
const notice = ref('')
const name = ref('')
const active = ref(true)
const selected = ref(null)

async function request(id, options) {
  const response = await fetch(`/api/v1/admin/catalogos/${props.type}${id === null ? '' : '/' + id}`, options)
  if (response.status === 401 || response.status === 403) emit('session-ended')
  if (response.status === 409) throw new Error('duplicateCatalogName')
  if (!response.ok) throw new Error('sessionFailed')
  return response.json()
}

async function load() {
  busy.value = true
  notice.value = ''
  try {
    items.value = await request(null)
  } catch (error) {
    notice.value = t(error.message) ? error.message : 'sessionFailed'
  } finally {
    busy.value = false
  }
}

function choose(item) {
  selected.value = item?.id ?? null
  name.value = item?.nombre ?? ''
  active.value = item?.activo ?? true
  notice.value = ''
}

async function save() {
  busy.value = true
  notice.value = ''
  try {
    await request(selected.value, {
      method: selected.value === null ? 'POST' : 'PUT',
      headers: { 'X-Abonos-Request': '1', 'Content-Type': 'application/json' },
      body: JSON.stringify({ nombre: name.value, activo: active.value }),
    })
    choose(null)
    items.value = await request(null)
    notice.value = 'saved'
  } catch (error) {
    notice.value = t(error.message) ? error.message : 'sessionFailed'
  } finally {
    busy.value = false
  }
}

onMounted(load)
</script>

<template>
  <section class="info-panel access-card space-y-3" :aria-busy="busy">
    <h3 class="text-xl font-semibold">{{ t(title) }}</h3>
    <p v-if="notice" role="status">{{ t(notice) }}</p>
    <ul v-if="items.length" class="divide-y divide-[#dbe4de]">
      <li v-for="item in items" :key="item.id" class="flex flex-wrap items-center justify-between gap-2 py-2">
        <span>{{ item.nombre }} · {{ t(item.activo ? 'active' : 'inactive') }}</span>
        <button class="text-button" type="button" :disabled="busy" @click="choose(item)">{{ t('edit') }}</button>
      </li>
    </ul>
    <p v-else-if="!busy && !notice">{{ t('noAdminItems') }}</p>
    <form class="space-y-3" @submit.prevent="save">
      <label>
        {{ t(selected === null ? 'newCatalogName' : 'catalogName') }}
        <input v-model.trim="name" required maxlength="100">
      </label>
      <label class="flex! items-center gap-2">
        <input v-model="active" type="checkbox" class="w-auto! min-h-0!"> {{ t('active') }}
      </label>
      <button class="button button-primary" type="submit" :disabled="busy">{{ t('save') }}</button>
      <button v-if="selected !== null" class="text-button ms-3" type="button" :disabled="busy" @click="choose(null)">{{ t('cancel') }}</button>
    </form>
  </section>
</template>
