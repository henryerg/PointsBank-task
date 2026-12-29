import type { ButtonHTMLAttributes } from 'react'

const styles = {
  primary: 'bg-slate-900 text-white hover:bg-slate-700',
  secondary: 'border border-slate-400 bg-white text-slate-900 hover:bg-slate-100',
}

interface ButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  variant?: keyof typeof styles
}

export function Button({ variant = 'primary', type = 'button', ...props }: ButtonProps) {
  return (
    <button
      {...props}
      type={type}
      className={
        'rounded-md px-4 py-2 text-sm font-medium focus-visible:outline-2 ' +
        'focus-visible:outline-offset-2 focus-visible:outline-blue-700 ' +
        `disabled:cursor-not-allowed disabled:opacity-60 ${styles[variant]}`
      }
    />
  )
}
