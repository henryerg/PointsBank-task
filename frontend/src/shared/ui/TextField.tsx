import { type InputHTMLAttributes, useId } from 'react'
import { controlStyle } from './styles.ts'

interface TextFieldProps
  extends Omit<InputHTMLAttributes<HTMLInputElement>, 'onChange' | 'className' | 'id'> {
  label: string
  value: string
  onChange: (value: string) => void
  hint?: string
  error?: string | null
}

export function TextField({ label, hint, error, onChange, ...input }: TextFieldProps) {
  const id = useId()
  const description = error ?? hint

  return (
    <div>
      <label htmlFor={id} className="text-sm font-medium">
        {label}
      </label>
      <input
        {...input}
        id={id}
        className={controlStyle}
        aria-invalid={error ? true : undefined}
        aria-describedby={description ? `${id}-description` : undefined}
        onChange={(event) => onChange(event.target.value)}
      />
      {description && (
        <p
          id={`${id}-description`}
          className={`mt-1 text-sm ${error ? 'text-red-700' : 'text-slate-600'}`}
        >
          {description}
        </p>
      )}
    </div>
  )
}
