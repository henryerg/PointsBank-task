/** Reads a membership number in its canonical form, 6 to 20 capitals and digits, or null. */
export function parseMembershipNumber(input: string): string | null {
  const number = input.trim()
  // Checked before the conversion, which turns ß into SS and ı into I.
  return /^[A-Za-z0-9]{6,20}$/.test(number) ? number.toUpperCase() : null
}
