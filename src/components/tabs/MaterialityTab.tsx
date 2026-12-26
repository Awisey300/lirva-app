import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import { AttachmentsPanel } from '@/components/AttachmentsPanel'
import type { EngagementMateriality, MaterialityBenchmark } from '@/types/database'
import { RaiseReviewNote } from '@/components/RaiseReviewNote'

interface Props {
  engagementId: number
}

const BENCHMARKS: MaterialityBenchmark[] = [
  'Revenue', 'Gross profit', 'Profit before tax', 'Total assets',
  'Net assets', 'Total expenses', 'Gross assets', 'Other',
]

const DEFAULT_PERCENTAGES: Partial<Record<MaterialityBenchmark, number>> = {
  'Revenue': 1,
  'Gross profit': 5,
  'Profit before tax': 5,
  'Total assets': 1,
  'Net assets': 2,
  'Total expenses': 1,
  'Gross assets': 1,
}

export function MaterialityTab({ engagementId }: Props) {
  const [mat, setMat] = useState<EngagementMateriality | null>(null)
  const [form, setForm] = useState({
    benchmark: 'Profit before tax' as MaterialityBenchmark,
    benchmark_amount: 0,
    percentage: 5,
    pm_percentage: 75,
    trivial_percentage: 5,
    rationale: '',
    specific_materiality: '' as string,
    specific_materiality_items: '',
    prior_year_overall: '' as string,
  })
  const [loading, setLoading] = useState(true)
  const [saving, setSaving] = useState(false)
  const [message, setMessage] = useState<string | null>(null)

  const fetchMat = useCallback(async () => {
    const { data } = await supabase
      .from('engagement_materiality')
      .select('*')
      .eq('engagement_id', engagementId)
      .maybeSingle()
    if (data) {
      setMat(data as EngagementMateriality)
      setForm({
        benchmark: data.benchmark,
        benchmark_amount: data.benchmark_amount,
        percentage: data.percentage,
        pm_percentage: data.pm_percentage,
        trivial_percentage: data.trivial_percentage,
        rationale: data.rationale ?? '',
        specific_materiality: data.specific_materiality?.toString() ?? '',
        specific_materiality_items: data.specific_materiality_items ?? '',
        prior_year_overall: data.prior_year_overall?.toString() ?? '',
      })
    }
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchMat() }, [fetchMat])
  useRealtimeSubscription('engagement_materiality', fetchMat, `engagement_id=eq.${engagementId}`)

  // Computed values
  const overall = Math.round(form.benchmark_amount * (form.percentage / 100))
  const pm = Math.round(overall * (form.pm_percentage / 100))
  const trivial = Math.round(overall * (form.trivial_percentage / 100))

  async function handleSave() {
    setSaving(true)
    setMessage(null)

    const payload = {
      engagement_id: engagementId,
      benchmark: form.benchmark,
      benchmark_amount: form.benchmark_amount,
      percentage: form.percentage,
      overall_materiality: overall,
      pm_percentage: form.pm_percentage,
      performance_materiality: pm,
      trivial_percentage: form.trivial_percentage,
      trivial_threshold: trivial,
      rationale: form.rationale || 'See ISA 320 considerations',
      specific_materiality: form.specific_materiality ? parseFloat(form.specific_materiality) : null,
      specific_materiality_items: form.specific_materiality_items || null,
      prior_year_overall: form.prior_year_overall ? parseFloat(form.prior_year_overall) : null,
    }

    if (mat) {
      const { error } = await supabase
        .from('engagement_materiality')
        .update({ ...payload, updated_at: new Date().toISOString() })
        .eq('id', mat.id)
      if (error) setMessage(`Error: ${error.message}`)
      else setMessage('Saved')
    } else {
      const { error } = await supabase
        .from('engagement_materiality')
        .insert(payload)
      if (error) setMessage(`Error: ${error.message}`)
      else { setMessage('Saved'); fetchMat() }
    }
    setSaving(false)
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading materiality...</p>

  return (
    <div>
      <h2 style={{ marginBottom: 8 }}>Materiality</h2>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 24, fontSize: 14 }}>
        ISA 320 — Determine overall materiality, performance materiality, and the trivial threshold.
      </p>

      {message && (
        <div style={{ marginBottom: 16, padding: '8px 12px', borderRadius: 'var(--radius)', background: message.startsWith('Error') ? 'var(--danger-bg)' : 'var(--accent-bg)', fontSize: 13 }}>
          {message}
        </div>
      )}

      {/* Summary cards */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(160px, 1fr))', gap: 16, marginBottom: 24 }}>
        {[
          { label: 'Overall materiality', value: overall, color: 'var(--accent)' },
          { label: 'Performance materiality', value: pm, color: '#3b82f6' },
          { label: 'Trivial threshold', value: trivial, color: 'var(--fg-muted)' },
        ].map(c => (
          <div key={c.label} className="card" style={{ padding: 16 }}>
            <div style={{ fontSize: 28, fontFamily: 'var(--font-heading)', fontWeight: 700, color: c.color }}>
              {c.value > 0 ? `£${c.value.toLocaleString()}` : '—'}
            </div>
            <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>{c.label}</div>
          </div>
        ))}
      </div>

      {/* Benchmark section */}
      <div className="card" style={{ marginBottom: 16, maxWidth: 720 }}>
        <h3 style={{ marginBottom: 16 }}>Benchmark</h3>
        <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 16 }}>
          <div>
            <label>Benchmark</label>
            <select
              value={form.benchmark}
              onChange={e => {
                const b = e.target.value as MaterialityBenchmark
                setForm(f => ({
                  ...f,
                  benchmark: b,
                  percentage: DEFAULT_PERCENTAGES[b] ?? f.percentage,
                }))
              }}
            >
              {BENCHMARKS.map(b => <option key={b} value={b}>{b}</option>)}
            </select>
          </div>
          <div>
            <label>Benchmark amount (£)</label>
            <input
              type="number"
              value={form.benchmark_amount || ''}
              onChange={e => setForm(f => ({ ...f, benchmark_amount: parseFloat(e.target.value) || 0 }))}
              placeholder="e.g. 5000000"
            />
          </div>
          <div>
            <label>% of benchmark → Overall</label>
            <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
              <input
                type="number"
                step="0.1"
                min="0.1"
                max="100"
                value={form.percentage}
                onChange={e => setForm(f => ({ ...f, percentage: parseFloat(e.target.value) || 0 }))}
                style={{ maxWidth: 100 }}
              />
              <span style={{ fontSize: 13, color: 'var(--fg-muted)' }}>
                = £{overall.toLocaleString()}
              </span>
            </div>
          </div>
          <div>
            <label>Prior year overall (£)</label>
            <input
              type="number"
              value={form.prior_year_overall}
              onChange={e => setForm(f => ({ ...f, prior_year_overall: e.target.value }))}
              placeholder="For comparison"
            />
          </div>
        </div>
      </div>

      {/* PM and trivial */}
      <div className="card" style={{ marginBottom: 16, maxWidth: 720 }}>
        <h3 style={{ marginBottom: 16 }}>Performance materiality &amp; trivial threshold</h3>
        <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 16 }}>
          <div>
            <label>PM as % of overall</label>
            <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
              <input
                type="number"
                step="5"
                min="50"
                max="95"
                value={form.pm_percentage}
                onChange={e => setForm(f => ({ ...f, pm_percentage: parseFloat(e.target.value) || 75 }))}
                style={{ maxWidth: 100 }}
              />
              <span style={{ fontSize: 13, color: 'var(--fg-muted)' }}>
                = £{pm.toLocaleString()}
              </span>
            </div>
            <span style={{ fontSize: 11, color: 'var(--fg-muted)' }}>
              ISA 320: Typically 50–95% (lower = more testing)
            </span>
          </div>
          <div>
            <label>Trivial as % of overall</label>
            <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
              <input
                type="number"
                step="1"
                min="1"
                max="10"
                value={form.trivial_percentage}
                onChange={e => setForm(f => ({ ...f, trivial_percentage: parseFloat(e.target.value) || 5 }))}
                style={{ maxWidth: 100 }}
              />
              <span style={{ fontSize: 13, color: 'var(--fg-muted)' }}>
                = £{trivial.toLocaleString()}
              </span>
            </div>
            <span style={{ fontSize: 11, color: 'var(--fg-muted)' }}>
              ISA 450: Typically 3–5% of overall
            </span>
          </div>
        </div>
      </div>

      {/* Specific materiality */}
      <div className="card" style={{ marginBottom: 16, maxWidth: 720 }}>
        <h3 style={{ marginBottom: 16 }}>Specific materiality (ISA 320.10)</h3>
        <div style={{ display: 'grid', gap: 16 }}>
          <div>
            <label>Specific materiality amount (£)</label>
            <input
              type="number"
              value={form.specific_materiality}
              onChange={e => setForm(f => ({ ...f, specific_materiality: e.target.value }))}
              placeholder="If applicable — e.g. for related party disclosures"
            />
          </div>
          <div>
            <label>Items subject to specific materiality</label>
            <textarea
              value={form.specific_materiality_items}
              onChange={e => setForm(f => ({ ...f, specific_materiality_items: e.target.value }))}
              rows={2}
              placeholder="e.g. Director remuneration, related party transactions..."
            />
          </div>
        </div>
      </div>

      {/* Rationale */}
      <div className="card" style={{ marginBottom: 16, maxWidth: 720 }}>
        <h3 style={{ marginBottom: 12 }}>Rationale</h3>
        <textarea
          value={form.rationale}
          onChange={e => setForm(f => ({ ...f, rationale: e.target.value }))}
          rows={4}
          placeholder="Explain the choice of benchmark, percentage, and any judgements applied..."
        />
      </div>

      {/* Save */}
      <div style={{ display: 'flex', gap: 12, alignItems: 'center', marginBottom: 8 }}>
        <button className="btn btn-primary" onClick={handleSave} disabled={saving}>
          {saving ? 'Saving...' : mat ? 'Save changes' : 'Set materiality'}
        </button>
      </div>

      {/* Attachments — materiality workpapers, calculation sheets, etc. */}
      <div style={{ maxWidth: 720 }}>
        <AttachmentsPanel
          engagementId={engagementId}
          tabRef="materiality"
          label="Supporting documents"
        />
      </div>

      <RaiseReviewNote engagementId={engagementId} workpaperRef="materiality" />
    </div>
  )
}
