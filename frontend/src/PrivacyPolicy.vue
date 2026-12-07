<script setup>
import { onMounted, ref } from 'vue'

import { t } from './i18n.js'

defineProps({ dateTime: { type: Intl.DateTimeFormat, required: true } })
const policy = ref(null)
const busy = ref(true)
const failed = ref(false)

async function load() {
  busy.value = true
  failed.value = false
  try {
    const response = await fetch('/api/v1/public/politica-privacidad')
    if (!response.ok) throw new Error('privacy')
    policy.value = await response.json()
  } catch {
    failed.value = true
  } finally {
    busy.value = false
  }
}
onMounted(load)
</script>

<template>
  <main id="contenido" class="page-width access-panel access-panel-wide" tabindex="-1">
    <h1>{{ t('privacy') }}</h1>
    <p v-if="busy" class="mt-4" role="status">{{ t('loading') }}</p>
    <div v-else-if="failed" class="mt-4">
      <p role="alert">{{ t('failedContent') }}</p>
      <button type="button" class="text-button" @click="load">{{ t('retry') }}</button>
    </div>
    <article v-else-if="policy" class="info-panel access-card">
      <p>{{ t('policyVersion') }} {{ policy.version }} · {{ dateTime.format(new Date(policy.publicada)) }}</p>
      <p class="mt-3 whitespace-pre-wrap">{{ policy.contenido }}</p>
    </article>
    <p v-else class="mt-4">{{ t('noPolicy') }}</p>
  </main>
</template>
