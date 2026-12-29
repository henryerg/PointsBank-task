import { screen } from '@testing-library/react'
import { expect, test } from 'vitest'
import { fakeApi, json, timeout } from '../test/fakeApi.ts'
import { renderApp } from '../test/renderApp.tsx'

const buyers = { data: [{ id: 'b1', name: 'Alpine Hotels' }] }

test('keeps the selected buyer when the page changes', async () => {
  const api = fakeApi()
  api.on('GET /buyers', () => json(buyers))
  api.on('GET /buyers/b1/balance', () => json({ data: { balance_cents: 0 } }))
  api.on('GET /buyers/b1/awards', () => json({ data: [], next_cursor: null }))
  const user = renderApp()

  expect(screen.getByRole('link', { name: 'Awards' })).toHaveAttribute('aria-current', 'page')
  expect(await screen.findByText('Select a buyer to continue.')).toBeInTheDocument()
  await user.selectOptions(await screen.findByLabelText('Buyer'), 'Alpine Hotels')

  await user.click(screen.getByRole('link', { name: 'Statements' }))
  expect(await screen.findByRole('heading', { name: 'Statements', level: 1 })).toBeInTheDocument()
  expect(screen.getByLabelText('Buyer')).toHaveDisplayValue('Alpine Hotels')
  expect(screen.getByRole('button', { name: 'Show statement' })).toBeInTheDocument()
})

test('says when there are no buyers', async () => {
  fakeApi().on('GET /buyers', () => json({ data: [] }))
  renderApp()

  expect(await screen.findByText('There are no buyers yet.')).toBeInTheDocument()
})

test('offers to load the buyers again after a failure', async () => {
  fakeApi().on('GET /buyers', timeout, timeout, () => json(buyers))
  const user = renderApp()

  await user.click(await screen.findByRole('button', { name: 'Try again' }))
  expect(await screen.findByLabelText('Buyer')).toBeInTheDocument()
})
