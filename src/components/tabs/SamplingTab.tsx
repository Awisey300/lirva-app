import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import type {
  EngagementSample,
  SampleItem,
  SamplingMethod,
  SamplingPurpose,
  SampleStatus,
  SampleItemResult,
} from '@/types/database'

const AREA_NAMES: Record<string, string> = {
  CSH: 'Cash', REC: 'Receivables', INV: 'Inventory', PPE: 'PPE',
  PAY: 'Payables', LON: 'Loans', PRV: 'Provisions', LEA: 'Leases',
  EQY: 'Equity', REV: 'Revenue', PUR: 'Purchases', EXP: 'Expenses',
  PRL: 'Payroll', TAX: 'Tax', GCN: 'Going concern', MOJ: 'Judgments',
  RPT: 'Reporting', EST: 'Estimates',
}

interface Props { engagementId: number }

type SubTab = 'samples' | 'items'

const EMPTY_SAMPLE = {
  area_code: 'REV',
  population_description: '',
  population_size: '',
  population_value: '',
  sampling_method: 'Random' as SamplingMethod,
  confidence_level: '95',
  expected_error_rate: '0',
  tolerable_misstatement: '',
  tolerable_deviation_rate: '5',
  purpose: 'Substantive' as SamplingPurpose,
  rationale: '',
}

export function SamplingTab({ engagementId }: Props) {
  const [samples, setSamples] = useState<EngagementSample[]>([])
  const [items, setItems] = useState<SampleItem[]>([])
  const [loading, setLoading] = useState(true)
  const [subTab, setSubTab] = useState<SubTab>('samples')
  const [showForm, setShowForm] = useState(false)
  const [activeSample, setActiveSample] = useState<number | null>(null)
  const [form, setForm] = useState({ ...EMPTY_SAMPLE })

  const fetchAll = useCallback(async () => {
    const [samplesRes, itemsRes] = await Promise.all([
      supabase.from('engagement_samples').select('*').eq('engagement_id', engagementId).order('id'),
      supabase.from('sample_items').select('*').order('sequence'),
    ])
    setSamples((samplesRes.data as EngagementSample[]) ?? [])

    // Filter items for this engagement's samples
    const sampleIds = new Set((samplesRes.data ?? []).map((s: any) => s.id))
    setItems(((itemsRes.data as SampleItem[]) ?? []).filter(i => sampleIds.has(i.sample_id)))
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAll() }, [fetchAll])
  useRealtimeSubscription('engagement_samples', fetchAll, `engagement_id=eq.${engagementId}`)

  function calculateSampleSize(): number {
    const method = form.sampling_method
    const popSize = parseInt(form.population_size) || 0
    const popValue = parseFloat(form.population_value) || 0
    const confidence = parseFloat(form.confidence_level) || 95
    const expectedErr = parseFloat(form.expected_error_rate) || 0
    const tolerableMis = parseFloat(form.tolerable_misstatement) || 0
    const tolerableDev = parseFloat(form.tolerable_deviation_rate) || 5

    if (method === 'Monetary unit' && tolerableMis > 0 && popValue > 0) {
      // MUS: n = BV × CF / (TM - EE)
      const cf = confidence >= 99 ? 4.61 : confidence >= 95 ? 3.00 : confidence >= 90 ? 2.31 : 1.61
      const ef = expectedErr === 0 ? 1.0 : expectedErr <= tolerableMis * 0.1 ? 1.5 : 1.6
      return Math.max(Math.ceil((popValue * cf * ef) / (tolerableMis - expectedErr)), 1)
    }

    if (form.purpose === 'Controls') {
      // Attribute sampling
      const z = confidence >= 99 ? 2.576 : confidence >= 95 ? 1.96 : confidence >= 90 ? 1.645 : 1.282
      const p = expectedErr / 100
      const e = (tolerableDev - expectedErr) / 100
      if (e <= 0) return 999
      let n = (z * z * p * (1 - p)) / (e * e)
      if (expectedErr === 0) {
        const mins: Record<number, number> = { 2: 149, 3: 99, 5: 59, 7: 42, 10: 29, 15: 19, 20: 14 }
        const key = Object.keys(mins).map(Number).find(k => tolerableDev <= k)
        if (key) n = Math.max(n, mins[key])
      }
      return Math.max(Math.ceil(n), 1)
    }

    // Random / stratified / haphazard — simple proportional
    if (popSize > 0) {
      return Math.max(Math.ceil(popSize * 0.1), 25) // Rule of thumb minimum
    }

    return 25
  }

  async function addSample() {
    if (!form.population_description.trim()) return
    const size = calculateSampleSize()
    const { error } = await supabase.from('engagement_samples').insert({
      engagement_id: engagementId,
      area_code: form.area_code,
      population_description: form.population_description,
      population_size: parseInt(form.population_size) || 0,
      population_value: form.population_value ? parseFloat(form.population_value) : null,
      sampling_method: form.sampling_method,
      confidence_level: parseFloat(form.confidence_level) || 95,
      expected_error_rate: parseFloat(form.expected_error_rate) || 0,
      tolerable_misstatement: form.tolerable_misstatement ? parseFloat(form.tolerable_misstatement) : null,
      tolerable_deviation_rate: form.tolerable_deviation_rate ? parseFloat(form.tolerable_deviation_rate) : null,
      calculated_sample_size: size,
      purpose: form.purpose,
      rationale: form.rationale || null,
      status: 'Draft',
    })
    if (error) alert(error.message)
    else { setForm({ ...EMPTY_SAMPLE }); setShowForm(false) }
  }

  async function generateItems(sampleId: number, size: number) {
    // Generate placeholder items for the auditor to fill
    const existing = items.filter(i => i.sample_id === sampleId)
    if (existing.length > 0) {
      if (!confirm(`${existing.length} items already exist. Add ${size} more?`)) return
    }
    const startSeq = existing.length + 1
    const newItems = Array.from({ length: size }, (_, i) => ({
      sample_id: sampleId,
      sequence: startSeq + i,
      item_reference: `Item ${startSeq + i}`,
      tested: false,
    }))
    const { error } = await supabase.from('sample_items').insert(newItems)
    if (error) alert(error.message)
    else fetchAll()
  }

  async function updateSampleStatus(id: number, status: SampleStatus) {
    await supabase.from('engagement_samples').update({ status }).eq('id', id)
  }

  async function updateItem(itemId: number, field: string, value: unknown) {
    await supabase.from('sample_items').update({ [field]: value } as any).eq('id', itemId)
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading samples...</p>

  const activeItems = activeSample ? items.filter(i => i.sample_id === activeSample) : []
  const activeSampleObj = samples.find(s => s.id === activeSample)

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8 }}>
        <h2>Sampling</h2>
        <button className="btn btn-primary" onClick={() => setShowForm(true)}>+ New sample</button>
      </div>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 16, fontSize: 14 }}>
        ISA 530 — Sample definitions, calculated sizes, and item selection. {samples.length} sample{samples.length !== 1 ? 's' : ''} defined.
      </p>

      {/* Sub-tabs */}
      <div style={{ display: 'flex', gap: 0, borderBottom: '2px solid var(--border)', marginBottom: 24 }}>
        {([
          { key: 'samples' as SubTab, label: `Sample definitions (${samples.length})` },
          { key: 'items' as SubTab, label: `Items${activeSampleObj ? ` — ${activeSampleObj.population_description.slice(0, 30)}` : ''} (${activeItems.length})` },
        ]).map(t => (
          <button
            key={t.key}
            onClick={() => setSubTab(t.key)}
            style={{
              padding: '8px 16px', fontSize: 13, fontWeight: 500,
              background: 'none', border: 'none',
              borderBottom: subTab === t.key ? '2px solid var(--accent)' : '2px solid transparent',
              color: subTab === t.key ? 'var(--accent)' : 'var(--fg-muted)',
              cursor: 'pointer', marginBottom: -2,
            }}
          >
            {t.label}
          </button>
        ))}
      </div>

      {/* New sample form */}
      {showForm && (
        <div className="card" style={{ marginBottom: 24 }}>
          <h3 style={{ marginBottom: 12 }}>Define a sample</h3>
          <div style={{ display: 'grid', gap: 12 }}>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: 12 }}>
              <div>
                <label>Area</label>
                <select value={form.area_code} onChange={e => setForm(f => ({ ...f, area_code: e.target.value }))}>
                  {Object.entries(AREA_NAMES).map(([code, name]) => (
                    <option key={code} value={code}>{code} — {name}</option>
                  ))}
                </select>
              </div>
              <div>
                <label>Method</label>
                <select value={form.sampling_method} onChange={e => setForm(f => ({ ...f, sampling_method: e.target.value as SamplingMethod }))}>
                  {(['Random', 'Monetary unit', 'Stratified', 'Targeted', 'Haphazard'] as SamplingMethod[]).map(m => (
                    <option key={m} value={m}>{m}</option>
                  ))}
                </select>
              </div>
              <div>
                <label>Purpose</label>
                <select value={form.purpose} onChange={e => setForm(f => ({ ...f, purpose: e.target.value as SamplingPurpose }))}>
                  {(['Substantive', 'Controls', 'Dual purpose'] as SamplingPurpose[]).map(p => (
                    <option key={p} value={p}>{p}</option>
                  ))}
                </select>
              </div>
            </div>
            <div>
              <label>Population description</label>
              <input
                value={form.population_description}
                onChange={e => setForm(f => ({ ...f, population_description: e.target.value }))}
                placeholder="e.g. Sales invoices > £500 for the period..."
              />
            </div>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr 1fr', gap: 12 }}>
              <div>
                <label>Population size</label>
                <input type="number" value={form.population_size} onChange={e => setForm(f => ({ ...f, population_size: e.target.value }))} placeholder="Items" />
              </div>
              <div>
                <label>Population value (£)</label>
                <input type="number" value={form.population_value} onChange={e => setForm(f => ({ ...f, population_value: e.target.value }))} placeholder="Total" />
              </div>
              <div>
                <label>Confidence (%)</label>
                <input type="number" value={form.confidence_level} onChange={e => setForm(f => ({ ...f, confidence_level: e.target.value }))} />
              </div>
              <div>
                <label>{form.purpose === 'Controls' ? 'Tolerable deviation (%)' : 'Tolerable misstatement (£)'}</label>
                <input
                  type="number"
                  value={form.purpose === 'Controls' ? form.tolerable_deviation_rate : form.tolerable_misstatement}
                  onChange={e => setForm(f => form.purpose === 'Controls'
                    ? { ...f, tolerable_deviation_rate: e.target.value }
                    : { ...f, tolerable_misstatement: e.target.value }
                  )}
                />
              </div>
            </div>
            <div>
              <label>Rationale</label>
              <textarea
                value={form.rationale}
                onChange={e => setForm(f => ({ ...f, rationale: e.target.value }))}
                rows={2}
                placeholder="Why this method and parameters..."
              />
            </div>

            {/* Live preview */}
            <div style={{ padding: '12px 16px', background: 'var(--bg-subtle)', borderRadius: 'var(--radius)', fontSize: 14 }}>
              <strong>Calculated sample size: </strong>
              <span style={{ fontSize: 20, fontFamily: 'var(--font-heading)', fontWeight: 700, color: 'var(--accent)' }}>
                {calculateSampleSize()}
              </span>
              <span style={{ color: 'var(--fg-muted)', marginLeft: 8 }}>items</span>
            </div>

            <div style={{ display: 'flex', gap: 8 }}>
              <button className="btn btn-primary" onClick={addSample}>Create sample</button>
              <button className="btn" onClick={() => setShowForm(false)}>Cancel</button>
            </div>
          </div>
        </div>
      )}

      {/* SAMPLES LIST */}
      {subTab === 'samples' && (
        samples.length === 0 ? (
          <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
            No samples defined yet.
          </div>
        ) : (
          <div style={{ overflowX: 'auto' }}>
            <table style={{ fontSize: 13 }}>
              <thead>
                <tr>
                  <th>Area</th>
                  <th>Population</th>
                  <th>Method</th>
                  <th>Purpose</th>
                  <th style={{ textAlign: 'right' }}>Size</th>
                  <th style={{ textAlign: 'right' }}>Items</th>
                  <th>Status</th>
                  <th>Actions</th>
                </tr>
              </thead>
              <tbody>
                {samples.map(s => {
                  const sItems = items.filter(i => i.sample_id === s.id)
                  const tested = sItems.filter(i => i.tested).length
                  return (
                    <tr key={s.id}>
                      <td style={{ fontWeight: 500 }}>{s.area_code}</td>
                      <td style={{ maxWidth: 200 }}>{s.population_description}</td>
                      <td><span className="badge">{s.sampling_method}</span></td>
                      <td><span className="badge">{s.purpose}</span></td>
                      <td style={{ textAlign: 'right', fontWeight: 600 }}>{s.calculated_sample_size}</td>
                      <td style={{ textAlign: 'right' }}>
                        {sItems.length > 0 ? `${tested}/${sItems.length}` : '—'}
                      </td>
                      <td>
                        <select
                          value={s.status}
                          onChange={e => updateSampleStatus(s.id, e.target.value as SampleStatus)}
                          style={{ fontSize: 12, padding: '4px 8px' }}
                        >
                          {(['Draft', 'Selected', 'In progress', 'Completed'] as SampleStatus[]).map(st => (
                            <option key={st} value={st}>{st}</option>
                          ))}
                        </select>
                      </td>
                      <td>
                        <div style={{ display: 'flex', gap: 4 }}>
                          {sItems.length === 0 && (
                            <button
                              className="btn"
                              style={{ fontSize: 11, padding: '3px 8px' }}
                              onClick={() => generateItems(s.id, s.calculated_sample_size)}
                            >
                              Generate items
                            </button>
                          )}
                          <button
                            className="btn"
                            style={{ fontSize: 11, padding: '3px 8px' }}
                            onClick={() => { setActiveSample(s.id); setSubTab('items') }}
                          >
                            View items
                          </button>
                        </div>
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
          </div>
        )
      )}

      {/* ITEMS LIST */}
      {subTab === 'items' && (
        !activeSample ? (
          <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
            Select a sample from the Samples tab to view its items.
          </div>
        ) : activeItems.length === 0 ? (
          <div className="card" style={{ textAlign: 'center', padding: 48 }}>
            <p style={{ color: 'var(--fg-muted)', marginBottom: 12 }}>No items generated yet.</p>
            <button className="btn btn-primary" onClick={() => generateItems(activeSample, activeSampleObj?.calculated_sample_size ?? 25)}>
              Generate {activeSampleObj?.calculated_sample_size ?? 25} items
            </button>
          </div>
        ) : (
          <div style={{ overflowX: 'auto' }}>
            <table style={{ fontSize: 13 }}>
              <thead>
                <tr>
                  <th>#</th>
                  <th>Reference</th>
                  <th>Description</th>
                  <th style={{ textAlign: 'right' }}>Value (£)</th>
                  <th>Tested</th>
                  <th>Result</th>
                  <th style={{ textAlign: 'right' }}>Misstatement</th>
                </tr>
              </thead>
              <tbody>
                {activeItems.map(item => (
                  <tr key={item.id} style={{ opacity: item.tested ? 1 : 0.7 }}>
                    <td>{item.sequence}</td>
                    <td>
                      <input
                        value={item.item_reference}
                        onChange={e => updateItem(item.id, 'item_reference', e.target.value)}
                        style={{ fontSize: 12, width: 120 }}
                      />
                    </td>
                    <td>
                      <input
                        value={item.item_description ?? ''}
                        onChange={e => updateItem(item.id, 'item_description', e.target.value || null)}
                        style={{ fontSize: 12, width: 180 }}
                        placeholder="Description..."
                      />
                    </td>
                    <td style={{ textAlign: 'right' }}>
                      <input
                        type="number"
                        value={item.item_value ?? ''}
                        onChange={e => updateItem(item.id, 'item_value', e.target.value ? parseFloat(e.target.value) : null)}
                        style={{ fontSize: 12, width: 80, textAlign: 'right' }}
                      />
                    </td>
                    <td>
                      <input
                        type="checkbox"
                        checked={item.tested}
                        onChange={e => updateItem(item.id, 'tested', e.target.checked)}
                      />
                    </td>
                    <td>
                      <select
                        value={item.result ?? ''}
                        onChange={e => updateItem(item.id, 'result', e.target.value || null)}
                        style={{ fontSize: 11, padding: '3px 6px' }}
                      >
                        <option value="">—</option>
                        {(['No exception', 'Exception - misstatement', 'Exception - deviation', 'Unable to test'] as SampleItemResult[]).map(r => (
                          <option key={r} value={r}>{r}</option>
                        ))}
                      </select>
                    </td>
                    <td style={{ textAlign: 'right' }}>
                      {(item.result === 'Exception - misstatement') && (
                        <input
                          type="number"
                          value={item.misstatement_amount ?? ''}
                          onChange={e => updateItem(item.id, 'misstatement_amount', e.target.value ? parseFloat(e.target.value) : null)}
                          style={{ fontSize: 12, width: 80, textAlign: 'right' }}
                          placeholder="£"
                        />
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
            <div style={{ marginTop: 12, fontSize: 13, color: 'var(--fg-muted)' }}>
              {activeItems.filter(i => i.tested).length} of {activeItems.length} tested ·{' '}
              {activeItems.filter(i => i.result?.includes('Exception')).length} exceptions found
            </div>
          </div>
        )
      )}
    </div>
  )
}
