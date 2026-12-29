import { screen } from '@testing-library/react'
import { expect, test } from 'vitest'
import { fakeApi, json, timeout } from '../test/fakeApi.ts'
import { renderApp } from '../test/renderApp.tsx'

const buyers = { data: [{ id: 'b1', name: 'Alpine Hotels' }] }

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
