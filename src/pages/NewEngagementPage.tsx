import { useState, useEffect } from 'react'
import { useNavigate } from 'react-router-dom'
import { supabase } from '@/lib/supabase'
import type { Entity, AuditTemplate, EntityType, AuditType } from '@/types/database'

const ENTITY_TYPES: EntityType[] = ['Company', 'LLP', 'Partnership', 'Sole trader', 'Fund', 'LP', 'Trust', 'Charity', 'Other']
const AUDIT_TYPES: AuditType[] = ['Statutory', 'PE fund', 'Group', 'AUP', 'Review', 'Other']

export function NewEngagementPage() {
  const navigate = useNavigate()
  const [step, setStep] = useState(1)
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState<string | null>(null)

  // Entity state
  const [entities, setEntities] = useState<Entity[]>([])
  const [entityMode, setEntityMode] = useState<'existing' | 'new'>('new')
  const [selectedEntityId, setSelectedEntityId] = useState<number | null>(null)
  const [entityName, setEntityName] = useState('')
  const [entityType, setEntityType] = useState<EntityType>('Company')

  // Template state
  const [templates, setTemplates] = useState<AuditTemplate[]>([])
  const [templateMode, setTemplateMode] = useState<'existing' | 'new'>('new')
  const [selectedTemplateId, setSelectedTemplateId] = useState<number | null>(null)
  const [templateName, setTemplateName] = useState('')
  const [auditType, setAuditType] = useState<AuditType>('Statutory')

  // Engagement state
  const [engagementName, setEngagementName] = useState('')
  const [periodEnd, setPeriodEnd] = useState('')
  const [reportDate, setReportDate] = useState('')

  // Load existing entities and templates
  useEffect(() => {
    async function load() {
      const [entRes, tmpRes] = await Promise.all([
        supabase.from('entities').select('*').order('name'),
        supabase.from('audit_templates').select('*').order('name'),
      ])
      if (entRes.data) setEntities(entRes.data as Entity[])
      if (tmpRes.data) setTemplates(tmpRes.data as AuditTemplate[])
      // If there are existing entities/templates, default to selecting them
      if (entRes.data && entRes.data.length > 0) {
        setEntityMode('existing')
        setSelectedEntityId(entRes.data[0].id)
      }
      if (tmpRes.data && tmpRes.data.length > 0) {
        setTemplateMode('existing')
        setSelectedTemplateId(tmpRes.data[0].id)
      }
    }
    load()
  }, [])

  // Auto-generate engagement name when entity name or period end changes
  useEffect(() => {
    const name = entityMode === 'existing'
      ? entities.find(e => e.id === selectedEntityId)?.name ?? ''
      : entityName
    if (name && periodEnd) {
      const year = new Date(periodEnd).getFullYear()
      setEngagementName(`${name} – FY${year} Audit`)
    }
  }, [entityMode, selectedEntityId, entityName, periodEnd, entities])

  async function handleSubmit() {
    setError(null)
    setSaving(true)

    try {
      // 1. Create or select entity
      let entityId: number
      if (entityMode === 'existing' && selectedEntityId) {
        entityId = selectedEntityId
      } else {
        if (!entityName.trim()) throw new Error('Entity name is required')
        const { data, error: err } = await supabase
          .from('entities')
          .insert({ name: entityName.trim(), entity_type: entityType, created_by: (await supabase.auth.getUser()).data.user!.id })
          .select()
          .single()
        if (err) throw new Error(`Failed to create entity: ${err.message}`)
        entityId = data.id
      }

      // 2. Create or select template
      let templateId: number
      if (templateMode === 'existing' && selectedTemplateId) {
        templateId = selectedTemplateId
      } else {
        if (!templateName.trim()) throw new Error('Template name is required')
        const { data, error: err } = await supabase
          .from('audit_templates')
          .insert({ name: templateName.trim(), audit_type: auditType, created_by: (await supabase.auth.getUser()).data.user!.id })
          .select()
          .single()
        if (err) throw new Error(`Failed to create template: ${err.message}`)
        templateId = data.id
      }

      // 3. Create engagement
      if (!engagementName.trim()) throw new Error('Engagement name is required')
      if (!periodEnd) throw new Error('Period end date is required')
      if (!reportDate) throw new Error('Report date is required')

      const { data: eng, error: engErr } = await supabase
        .from('engagements')
        .insert({
          entity_id: entityId,
          template_id: templateId,
          name: engagementName.trim(),
          period_end: periodEnd,
          report_date: reportDate,
          status: 'Setup',
          created_by: (await supabase.auth.getUser()).data.user!.id,
        })
        .select()
        .single()

      if (engErr) throw new Error(`Failed to create engagement: ${engErr.message}`)

      // Navigate to the new engagement
      navigate(`/engagement/${eng.id}`)
    } catch (e: unknown) {
      setError(e instanceof Error ? e.message : 'An unexpected error occurred')
      setSaving(false)
    }
  }

  const canProceedStep1 = entityMode === 'existing' ? !!selectedEntityId : !!entityName.trim()
  const canProceedStep2 = templateMode === 'existing' ? !!selectedTemplateId : (!!templateName.trim() && !!auditType)
  const canSubmit = !!engagementName.trim() && !!periodEnd && !!reportDate

  return (
    <div style={{ maxWidth: 640, margin: '0 auto' }}>
      <div style={{ marginBottom: 32 }}>
        <button
          onClick={() => navigate('/')}
          style={{
            background: 'none', border: 'none', color: 'var(--accent)',
            cursor: 'pointer', fontSize: 14, padding: 0, marginBottom: 16,
          }}
        >
          ← Back to portfolio
        </button>
        <h1>New engagement</h1>
        <p style={{ color: 'var(--fg-muted)', fontSize: 14 }}>
          Step {step} of 3 — {step === 1 ? 'Entity' : step === 2 ? 'Audit type' : 'Engagement details'}
        </p>
      </div>

      {/* Progress bar */}
      <div style={{
        display: 'flex', gap: 4, marginBottom: 32,
      }}>
        {[1, 2, 3].map(s => (
          <div key={s} style={{
            flex: 1, height: 4, borderRadius: 2,
            background: s <= step ? 'var(--accent)' : 'var(--border)',
            transition: 'background 0.2s',
          }} />
        ))}
      </div>

      {error && (
        <div style={{
          background: 'var(--danger-bg, #fee2e2)',
          color: 'var(--danger)',
          padding: '12px 16px',
          borderRadius: 8,
          marginBottom: 24,
          fontSize: 14,
        }}>
          {error}
        </div>
      )}

      {/* Step 1: Entity */}
      {step === 1 && (
        <div className="card" style={{ padding: 24 }}>
          <h2 style={{ marginBottom: 16, fontSize: 18 }}>Which entity is this audit for?</h2>

          {entities.length > 0 && (
            <div style={{ display: 'flex', gap: 8, marginBottom: 20 }}>
              <button
                className={`btn ${entityMode === 'existing' ? 'btn-primary' : ''}`}
                onClick={() => setEntityMode('existing')}
                style={{ fontSize: 13 }}
              >
                Existing entity
              </button>
              <button
                className={`btn ${entityMode === 'new' ? 'btn-primary' : ''}`}
                onClick={() => setEntityMode('new')}
                style={{ fontSize: 13 }}
              >
                New entity
              </button>
            </div>
          )}

          {entityMode === 'existing' && entities.length > 0 ? (
            <div>
              <label style={{ display: 'block', fontSize: 13, fontWeight: 500, marginBottom: 6 }}>
                Select entity
              </label>
              <select
                value={selectedEntityId ?? ''}
                onChange={e => setSelectedEntityId(Number(e.target.value))}
                style={{
                  width: '100%', padding: '10px 12px', borderRadius: 8,
                  border: '1px solid var(--border)', fontSize: 14,
                  background: 'var(--bg)', color: 'var(--fg)',
                }}
              >
                {entities.map(e => (
                  <option key={e.id} value={e.id}>
                    {e.name} ({e.entity_type})
                  </option>
                ))}
              </select>
            </div>
          ) : (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>
              <div>
                <label style={{ display: 'block', fontSize: 13, fontWeight: 500, marginBottom: 6 }}>
                  Entity name
                </label>
                <input
                  type="text"
                  value={entityName}
                  onChange={e => setEntityName(e.target.value)}
                  placeholder="e.g. Acme Holdings Ltd"
                  style={{
                    width: '100%', padding: '10px 12px', borderRadius: 8,
                    border: '1px solid var(--border)', fontSize: 14,
                    background: 'var(--bg)', color: 'var(--fg)',
                    boxSizing: 'border-box',
                  }}
                />
              </div>
              <div>
                <label style={{ display: 'block', fontSize: 13, fontWeight: 500, marginBottom: 6 }}>
                  Entity type
                </label>
                <select
                  value={entityType}
                  onChange={e => setEntityType(e.target.value as EntityType)}
                  style={{
                    width: '100%', padding: '10px 12px', borderRadius: 8,
                    border: '1px solid var(--border)', fontSize: 14,
                    background: 'var(--bg)', color: 'var(--fg)',
                  }}
                >
                  {ENTITY_TYPES.map(t => (
                    <option key={t} value={t}>{t}</option>
                  ))}
                </select>
              </div>
            </div>
          )}

          <div style={{ marginTop: 24, display: 'flex', justifyContent: 'flex-end' }}>
            <button
              className="btn btn-primary"
              disabled={!canProceedStep1}
              onClick={() => setStep(2)}
            >
              Next →
            </button>
          </div>
        </div>
      )}

      {/* Step 2: Audit type / template */}
      {step === 2 && (
        <div className="card" style={{ padding: 24 }}>
          <h2 style={{ marginBottom: 16, fontSize: 18 }}>What type of audit?</h2>

          {templates.length > 0 && (
            <div style={{ display: 'flex', gap: 8, marginBottom: 20 }}>
              <button
                className={`btn ${templateMode === 'existing' ? 'btn-primary' : ''}`}
                onClick={() => setTemplateMode('existing')}
                style={{ fontSize: 13 }}
              >
                Existing template
              </button>
              <button
                className={`btn ${templateMode === 'new' ? 'btn-primary' : ''}`}
                onClick={() => setTemplateMode('new')}
                style={{ fontSize: 13 }}
              >
                New template
              </button>
            </div>
          )}

          {templateMode === 'existing' && templates.length > 0 ? (
            <div>
              <label style={{ display: 'block', fontSize: 13, fontWeight: 500, marginBottom: 6 }}>
                Select template
              </label>
              <select
                value={selectedTemplateId ?? ''}
                onChange={e => setSelectedTemplateId(Number(e.target.value))}
                style={{
                  width: '100%', padding: '10px 12px', borderRadius: 8,
                  border: '1px solid var(--border)', fontSize: 14,
                  background: 'var(--bg)', color: 'var(--fg)',
                }}
              >
                {templates.map(t => (
                  <option key={t.id} value={t.id}>
                    {t.name} ({t.audit_type})
                  </option>
                ))}
              </select>
            </div>
          ) : (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>
              <div>
                <label style={{ display: 'block', fontSize: 13, fontWeight: 500, marginBottom: 6 }}>
                  Template name
                </label>
                <input
                  type="text"
                  value={templateName}
                  onChange={e => setTemplateName(e.target.value)}
                  placeholder="e.g. UK Statutory Audit"
                  style={{
                    width: '100%', padding: '10px 12px', borderRadius: 8,
                    border: '1px solid var(--border)', fontSize: 14,
                    background: 'var(--bg)', color: 'var(--fg)',
                    boxSizing: 'border-box',
                  }}
                />
              </div>
              <div>
                <label style={{ display: 'block', fontSize: 13, fontWeight: 500, marginBottom: 6 }}>
                  Audit type
                </label>
                <select
                  value={auditType}
                  onChange={e => setAuditType(e.target.value as AuditType)}
                  style={{
                    width: '100%', padding: '10px 12px', borderRadius: 8,
                    border: '1px solid var(--border)', fontSize: 14,
                    background: 'var(--bg)', color: 'var(--fg)',
                  }}
                >
                  {AUDIT_TYPES.map(t => (
                    <option key={t} value={t}>{t}</option>
                  ))}
                </select>
              </div>
            </div>
          )}

          <div style={{ marginTop: 24, display: 'flex', justifyContent: 'space-between' }}>
            <button className="btn" onClick={() => setStep(1)}>
              ← Back
            </button>
            <button
              className="btn btn-primary"
              disabled={!canProceedStep2}
              onClick={() => setStep(3)}
            >
              Next →
            </button>
          </div>
        </div>
      )}

      {/* Step 3: Engagement details */}
      {step === 3 && (
        <div className="card" style={{ padding: 24 }}>
          <h2 style={{ marginBottom: 16, fontSize: 18 }}>Engagement details</h2>

          <div style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>
            <div>
              <label style={{ display: 'block', fontSize: 13, fontWeight: 500, marginBottom: 6 }}>
                Engagement name
              </label>
              <input
                type="text"
                value={engagementName}
                onChange={e => setEngagementName(e.target.value)}
                placeholder="e.g. Acme Holdings – FY2024 Audit"
                style={{
                  width: '100%', padding: '10px 12px', borderRadius: 8,
                  border: '1px solid var(--border)', fontSize: 14,
                  background: 'var(--bg)', color: 'var(--fg)',
                  boxSizing: 'border-box',
                }}
              />
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 16 }}>
              <div>
                <label style={{ display: 'block', fontSize: 13, fontWeight: 500, marginBottom: 6 }}>
                  Period end date
                </label>
                <input
                  type="date"
                  value={periodEnd}
                  onChange={e => setPeriodEnd(e.target.value)}
                  style={{
                    width: '100%', padding: '10px 12px', borderRadius: 8,
                    border: '1px solid var(--border)', fontSize: 14,
                    background: 'var(--bg)', color: 'var(--fg)',
                    boxSizing: 'border-box',
                  }}
                />
              </div>
              <div>
                <label style={{ display: 'block', fontSize: 13, fontWeight: 500, marginBottom: 6 }}>
                  Report date
                </label>
                <input
                  type="date"
                  value={reportDate}
                  onChange={e => setReportDate(e.target.value)}
                  style={{
                    width: '100%', padding: '10px 12px', borderRadius: 8,
                    border: '1px solid var(--border)', fontSize: 14,
                    background: 'var(--bg)', color: 'var(--fg)',
                    boxSizing: 'border-box',
                  }}
                />
              </div>
            </div>

            {/* Summary */}
            <div style={{
              marginTop: 8, padding: 16, borderRadius: 8,
              background: 'var(--accent-bg, rgba(0,168,98,0.08))',
              fontSize: 13, color: 'var(--fg-muted)',
            }}>
              <strong style={{ color: 'var(--fg)' }}>Summary</strong>
              <div style={{ marginTop: 8, lineHeight: 1.8 }}>
                <div>Entity: <strong>{entityMode === 'existing' ? entities.find(e => e.id === selectedEntityId)?.name : entityName || '—'}</strong></div>
                <div>Audit type: <strong>
                  {templateMode === 'existing'
                    ? templates.find(t => t.id === selectedTemplateId)?.audit_type
                    : auditType}
                </strong></div>
                <div>Period end: <strong>{periodEnd ? new Date(periodEnd).toLocaleDateString('en-GB') : '—'}</strong></div>
                <div>Report date: <strong>{reportDate ? new Date(reportDate).toLocaleDateString('en-GB') : '—'}</strong></div>
              </div>
            </div>
          </div>

          <div style={{ marginTop: 24, display: 'flex', justifyContent: 'space-between' }}>
            <button className="btn" onClick={() => setStep(2)}>
              ← Back
            </button>
            <button
              className="btn btn-primary"
              disabled={!canSubmit || saving}
              onClick={handleSubmit}
            >
              {saving ? 'Creating...' : 'Create engagement'}
            </button>
          </div>
        </div>
      )}
    </div>
  )
}
