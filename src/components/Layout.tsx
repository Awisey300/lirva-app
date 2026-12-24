import { type ReactNode } from 'react'
import { Link, useLocation } from 'react-router-dom'
import { useAuth } from '@/contexts/AuthContext'

export function Layout({ children }: { children: ReactNode }) {
  const { user, firmRole, signOut } = useAuth()
  const location = useLocation()

  return (
    <div style={{ minHeight: '100vh', display: 'flex', flexDirection: 'column' }}>
      {/* Top nav */}
      <header style={{
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'space-between',
        padding: '12px 24px',
        borderBottom: '1px solid var(--border)',
        background: 'var(--bg-card)',
      }}>
        <Link to="/" style={{ textDecoration: 'none', display: 'flex', alignItems: 'baseline', gap: 8 }}>
          <span style={{
            fontFamily: 'var(--font-heading)',
            fontSize: 24,
            fontWeight: 700,
            color: 'var(--accent)',
          }}>
            lirva
          </span>
          <span style={{ fontSize: 13, color: 'var(--fg-muted)' }}>
            audit methodology
          </span>
        </Link>

        <div style={{ display: 'flex', alignItems: 'center', gap: 16 }}>
          {location.pathname !== '/' && (
            <Link to="/" className="btn" style={{ fontSize: 13 }}>
              ← Portfolio
            </Link>
          )}
          <span style={{ fontSize: 13, color: 'var(--fg-muted)' }}>
            {user?.email}
            {firmRole && <span className="badge" style={{ marginLeft: 8 }}>{firmRole}</span>}
          </span>
          <button className="btn" onClick={signOut} style={{ fontSize: 13 }}>
            Sign out
          </button>
        </div>
      </header>

      {/* Main content */}
      <main style={{ flex: 1, padding: '24px', maxWidth: 1280, margin: '0 auto', width: '100%' }}>
        {children}
      </main>
    </div>
  )
}
