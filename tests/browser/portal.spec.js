import { expect, test } from '@playwright/test'

test('portal bilingüe y navegación administrativa', async ({ page }) => {
  await page.goto('/?lang=es')
  await expect(page.getByRole('heading', { name: 'Bienvenido a nuestra comunidad' })).toBeVisible()
  await page.getByRole('combobox', { name: 'Idioma' }).selectOption('en')
  await expect(page.getByRole('heading', { name: 'Welcome to our community' })).toBeVisible()
  await expect(page.locator('html')).toHaveAttribute('lang', 'en')
  await page.getByRole('link', { name: 'Staff sign-in' }).click()
  await expect(page.getByRole('heading', { name: 'Staff sign-in' })).toBeVisible()
  await page.getByRole('button', { name: 'Forgot password?' }).click()
  await page.getByLabel('Email address').fill('ausente@example.test')
  await page.getByRole('button', { name: 'Send reset link' }).click()
  await expect(page.getByRole('status')).toHaveText('If an active account matches this email, you will receive a link.')
  await expect(page.locator('html')).toHaveAttribute('lang', 'en')
})

test('enlace administrativo retira el token de la URL y responde a un token desconocido', async ({ page }) => {
  // Un token de prueba ficticio, nunca una credencial emitida.
  await page.goto('/activar-cuenta?lang=es&token=' + 'A'.repeat(43))
  await expect(page.getByRole('heading', { name: 'Activar cuenta' })).toBeVisible()
  expect(new URL(page.url()).searchParams.has('token')).toBe(false)
  await page.getByLabel('Contraseña nueva', { exact: true }).fill('clave-unicamente-de-prueba')
  await page.getByLabel('Confirmar contraseña').fill('clave-unicamente-de-prueba')
  await page.getByRole('button', { name: 'Guardar' }).click()
  await expect(page.getByRole('alert')).toHaveText('El enlace venció o ya fue utilizado.')
})
