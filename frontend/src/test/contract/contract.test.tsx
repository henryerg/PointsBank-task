import { fireEvent, screen, within } from '@testing-library/react'
import { beforeEach, expect, test } from 'vitest'
import { fakeApi, json } from '../fakeApi.ts'
import { renderApp } from '../renderApp.tsx'
import awards from './awards.json'
import operations from './operations.json'
import statement from './statement.json'

// The JSON files are what the backend really answers: its `contract_test.exs` compares them
// with the API, whose figures come from the ledger. The amounts below are therefore checked
// from the ledger to the screen.

const BUYER = '/buyers/buyer-1'
let api: ReturnType<typeof fakeApi>

beforeEach(() => {
  api = fakeApi()
  api.on('GET /buyers', () => json(awards.buyers))
  api.on(`GET ${BUYER}/balance`, () => json(awards.balance))
  api.on(`GET ${BUYER}/awards`, () => json(awards.awards))
  api.on(`GET ${BUYER}/statements`, () => json(statement))
})

async function open(page: 'awards' | 'statements') {
  const user = renderApp(page)
  await user.selectOptions(await screen.findByLabelText('Buyer'), 'Alpine Hotels')
  return user
}

const figure = (label: string, container = document.body) =>
  within(container).getByText(label, { selector: 'dt' }).nextSibling?.textContent

test('a statement with fractional cents and three prices shows the figures of the ledger', async () => {
  const user = await open('statements')
  fireEvent.change(screen.getByLabelText('First day'), { target: { value: '2026-01-01' } })
  fireEvent.change(screen.getByLabelText('Last day'), { target: { value: '2026-01-31' } })
  await user.click(screen.getByRole('button', { name: 'Show statement' }))

  const rows = within(await screen.findByRole('table')).getAllByRole('row').slice(1)
  const pricesAndAmounts = rows.map((row) =>
    within(row)
      .getAllByRole('cell')
      .slice(4)
      .map((cell) => cell.textContent),
  )
  expect(pricesAndAmounts).toEqual([
    ['', '+€10.00'],
    ['€0.0085 per point', '−€0.86'],
    ['€0.012345 per point', '−€1.25'],
    ['€0.0085 per point', '+€0.43'],
    ['€0.004 per point', '−€0.00'],
  ])
  expect(
    ['Opening balance', 'Top-ups', 'Awards', 'Reversals', 'Closing balance'].map((l) => figure(l)),
  ).toEqual(['€0.00', '+€10.00', '−€2.11', '+€0.43', '€8.32'])
})

test('the balance and the awards show the figures of the ledger', async () => {
  await open('awards')

  const items = await screen.findAllByRole('listitem')
  expect(items.map((item) => [figure('Remaining', item), figure('Charged', item)])).toEqual([
    ['1 point', '€0.00'],
    ['101 points', '€1.25'],
    ['51 points', '€0.86'],
  ])
  expect(figure('Available prepaid balance')).toBe('€8.32')
})

test('an award and its refusals are understood', async () => {
  api.on(
    `POST ${BUYER}/awards`,
    () => json(operations.insufficient_balance, 422),
    () => json(operations.idempotency_conflict, 409),
    () => json(operations.awarded, 201),
  )
  const user = await open('awards')
  await user.type(screen.getByLabelText('Membership number'), 'MEMBER0001')
  await user.type(screen.getByLabelText('Points'), '10')
  const submit = () => user.click(screen.getByRole('button', { name: 'Award points' }))

  await submit()
  expect(await screen.findByText(/costs €4,000.00, but only €8.28 is available/)).toBeVisible()
  await submit()
  expect(await screen.findByText(/conflicts with an earlier request/)).toBeVisible()
  await submit()
  expect(await screen.findByText('10 points awarded to member MEMBER0001.')).toBeVisible()
})

test('a reversal and its refusal are understood', async () => {
  api.on(
    `POST ${BUYER}/awards/award-1/reversals`,
    () => json(operations.reversal_exceeds_remaining, 422),
    () => json(operations.reversed, 201),
  )
  const user = await open('awards')
  const buttons = await screen.findAllByRole('button', { name: /^Reverse award of 101 points/ })
  await user.click(buttons[1] as HTMLElement)

  await user.click(screen.getByRole('button', { name: 'Review reversal' }))
  await user.click(screen.getByRole('button', { name: 'Confirm reversal' }))
  expect(await screen.findByText(/only 50 points left to reverse/)).toBeVisible()

  await user.click(screen.getByRole('button', { name: 'Back' }))
  await user.click(screen.getByRole('button', { name: 'Review reversal' }))
  await user.click(screen.getByRole('button', { name: 'Confirm reversal' }))
  expect(await screen.findByText(/1 point reversed. €0.00 refunded/)).toBeVisible()
})
