import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import type {
  EngagementWorkspace,
  WorkspaceDocument,
  WorkspaceCategory,
  WorkspaceStatus,
  DocumentType,
  DocumentStatus,
} from '@/types/database'

interface WorkspaceWithDocs extends EngagementWorkspace {
  documents: WorkspaceDocument[]
}

interface Props {
  engagementId: number
}

const CATEGORIES: WorkspaceCategory[] = ['General', 'Planning', 'Fieldwork', 'Completion', 'Correspondence', 'Permanent file', 'Other']
const DOC_TYPES: DocumentType[] = ['Workpaper', 'Memo', 'Checklist', 'Correspondence', 'Confirmation', 'Schedule', 'Supporting document', 'Other']

export function WorkspacesTab({ engagementId }: Props) {
  const [workspaces, setWorkspaces] = useState<WorkspaceWithDocs[]>([])
  const [loading, setLoading] = useState(true)
  const [showWsForm, setShowWsForm] = useState(false)
  const [activeWs, setActiveWs] = useState<number | null>(null)
  const [showDocForm, setShowDocForm] = useState(false)
  const [wsForm, setWsForm] = useState({ name: '', description: '', category: 'General' as WorkspaceCategory })
  const [docForm, setDocForm] = useState({ title: '', document_type: 'Workpaper' as DocumentType, content: '' })

  const fetchAll = useCallback(async () => {
    const { data: wsData } = await supabase
      .from('engagement_workspaces')
      .select('*')
      .eq('engagement_id', engagementId)
      .order('sort')

    if (!wsData) { setLoading(false); return }

    const { data: docData } = await supabase
      .from('workspace_documents')
      .select('*')
      .eq('engagement_id', engagementId)
      .order('created_at')

    const docs = (docData as WorkspaceDocument[]) ?? []
    const enriched = (wsData as EngagementWorkspace[]).map(ws => ({
      ...ws,
      documents: docs.filter(d => d.workspace_id === ws.id),
    }))
    setWorkspaces(enriched)
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAll() }, [fetchAll])
  useRealtimeSubscription('engagement_workspaces', fetchAll, `engagement_id=eq.${engagementId}`)
  useRealtimeSubscription('workspace_documents', fetchAll, `engagement_id=eq.${engagementId}`)

  async function createWorkspace() {
    if (!wsForm.name.trim()) return
    const { error } = await supabase.from('engagement_workspaces').insert({
      engagement_id: engagementId,
      name: wsForm.name,
      description: wsForm.description || null,
      category: wsForm.category,
      sort: workspaces.length + 1,
      status: 'Open' as WorkspaceStatus,
    })
    if (error) alert(error.message)
    else { setWsForm({ name: '', description: '', category: 'General' }); setShowWsForm(false) }
  }

  async function addDocument(workspaceId: number) {
    if (!docForm.title.trim()) return
    const { error } = await supabase.from('workspace_documents').insert({
      workspace_id: workspaceId,
      engagement_id: engagementId,
      title: docForm.title,
      document_type: docForm.document_type,
      content: docForm.content || null,
      status: 'Draft' as DocumentStatus,
    })
    if (error) alert(error.message)
    else { setDocForm({ title: '', document_type: 'Workpaper', content: '' }); setShowDocForm(false) }
  }

  async function updateDocStatus(docId: number, status: DocumentStatus) {
    const update: Record<string, unknown> = { status }
    if (status === 'Prepared') update.preparer_sign_off = new Date().toISOString()
    if (status === 'Signed off') update.reviewer_sign_off = new Date().toISOString()
    await supabase.from('workspace_documents').update(update as any).eq('id', docId)
  }

  async function toggleWsStatus(wsId: number, currentStatus: WorkspaceStatus) {
    const next = currentStatus === 'Open' ? 'Closed' : 'Open'
    await supabase.from('engagement_workspaces').update({ status: next }).eq('id', wsId)
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading workspaces...</p>

  // Group by category
  const grouped = workspaces.reduce<Record<string, WorkspaceWithDocs[]>>((acc, ws) => {
    ;(acc[ws.category] ??= []).push(ws)
    return acc
  }, {})

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8 }}>
        <h2>Workspaces</h2>
        <button className="btn btn-primary" onClick={() => setShowWsForm(true)}>+ New workspace</button>
      </div>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 24, fontSize: 14 }}>
        Custom working paper folders. {workspaces.length} workspace{workspaces.length !== 1 ? 's' : ''}, {workspaces.reduce((n, ws) => n + ws.documents.length, 0)} documents total.
      </p>

      {/* New workspace form */}
      {showWsForm && (
        <div className="card" style={{ marginBottom: 24 }}>
          <h3 style={{ marginBottom: 12 }}>Create workspace</h3>
          <div style={{ display: 'grid', gap: 12 }}>
            <div style={{ display: 'grid', gridTemplateColumns: '2fr 1fr', gap: 12 }}>
              <div>
                <label>Name</label>
                <input
                  value={wsForm.name}
                  onChange={e => setWsForm(f => ({ ...f, name: e.target.value }))}
                  placeholder="e.g. Client correspondence, Permanent file..."
                />
              </div>
              <div>
                <label>Category</label>
                <select value={wsForm.category} onChange={e => setWsForm(f => ({ ...f, category: e.target.value as WorkspaceCategory }))}>
                  {CATEGORIES.map(c => <option key={c} value={c}>{c}</option>)}
                </select>
              </div>
            </div>
            <div>
              <label>Description</label>
              <input
                value={wsForm.description}
                onChange={e => setWsForm(f => ({ ...f, description: e.target.value }))}
                placeholder="Optional description..."
              />
            </div>
            <div style={{ display: 'flex', gap: 8 }}>
              <button className="btn btn-primary" onClick={createWorkspace}>Create</button>
              <button className="btn" onClick={() => setShowWsForm(false)}>Cancel</button>
            </div>
          </div>
        </div>
      )}

      {workspaces.length === 0 ? (
        <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
          No workspaces created yet. Create one to store ad-hoc working papers.
        </div>
      ) : (
        Object.entries(grouped).map(([category, wsList]) => (
          <div key={category} style={{ marginBottom: 24 }}>
            <h3 style={{ marginBottom: 12, color: 'var(--fg-muted)', fontSize: 13, textTransform: 'uppercase', letterSpacing: '0.05em' }}>
              {category}
            </h3>
            <div style={{ display: 'grid', gap: 12 }}>
              {wsList.map(ws => {
                const isOpen = activeWs === ws.id
                return (
                  <div key={ws.id} className="card" style={{ padding: 0, overflow: 'hidden' }}>
                    {/* Workspace header */}
                    <div
                      style={{
                        display: 'flex', justifyContent: 'space-between', alignItems: 'center',
                        padding: '12px 16px', cursor: 'pointer',
                        borderLeft: `4px solid ${ws.status === 'Closed' ? 'var(--accent)' : ws.status === 'Archived' ? 'var(--fg-muted)' : '#3b82f6'}`,
                      }}
                      onClick={() => setActiveWs(isOpen ? null : ws.id)}
                    >
                      <div>
                        <span style={{ fontWeight: 600 }}>{ws.name}</span>
                        {ws.workspace_code && (
                          <span style={{ marginLeft: 8, fontSize: 12, color: 'var(--fg-muted)' }}>{ws.workspace_code}</span>
                        )}
                        <span style={{ marginLeft: 8, fontSize: 12, color: 'var(--fg-muted)' }}>
                          ({ws.documents.length} doc{ws.documents.length !== 1 ? 's' : ''})
                        </span>
                      </div>
                      <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
                        <span className={`badge ${ws.status === 'Closed' ? '' : 'badge-warning'}`}>{ws.status}</span>
                        <span style={{ fontSize: 12 }}>{isOpen ? '▾' : '▸'}</span>
                      </div>
                    </div>

                    {/* Expanded: documents */}
                    {isOpen && (
                      <div style={{ padding: '0 16px 16px', borderTop: '1px solid var(--border)' }}>
                        {ws.description && (
                          <p style={{ fontSize: 13, color: 'var(--fg-muted)', margin: '12px 0' }}>{ws.description}</p>
                        )}

                        {/* Actions */}
                        <div style={{ display: 'flex', gap: 8, margin: '12px 0' }}>
                          <button className="btn" style={{ fontSize: 12 }} onClick={() => { setActiveWs(ws.id); setShowDocForm(true) }}>
                            + Add document
                          </button>
                          <button className="btn" style={{ fontSize: 12 }} onClick={() => toggleWsStatus(ws.id, ws.status)}>
                            {ws.status === 'Open' ? 'Close workspace' : 'Reopen workspace'}
                          </button>
                        </div>

                        {/* Add doc form */}
                        {showDocForm && activeWs === ws.id && (
                          <div style={{ padding: 12, background: 'var(--bg-subtle)', borderRadius: 'var(--radius)', marginBottom: 12 }}>
                            <div style={{ display: 'grid', gridTemplateColumns: '2fr 1fr', gap: 12, marginBottom: 12 }}>
                              <div>
                                <label>Title</label>
                                <input value={docForm.title} onChange={e => setDocForm(f => ({ ...f, title: e.target.value }))} placeholder="Document title..." />
                              </div>
                              <div>
                                <label>Type</label>
                                <select value={docForm.document_type} onChange={e => setDocForm(f => ({ ...f, document_type: e.target.value as DocumentType }))}>
                                  {DOC_TYPES.map(t => <option key={t} value={t}>{t}</option>)}
                                </select>
                              </div>
                            </div>
                            <div style={{ marginBottom: 12 }}>
                              <label>Content / notes</label>
                              <textarea value={docForm.content} onChange={e => setDocForm(f => ({ ...f, content: e.target.value }))} rows={3} placeholder="Working paper content..." />
                            </div>
                            <div style={{ display: 'flex', gap: 8 }}>
                              <button className="btn btn-primary" onClick={() => addDocument(ws.id)} style={{ fontSize: 12 }}>Add</button>
                              <button className="btn" onClick={() => setShowDocForm(false)} style={{ fontSize: 12 }}>Cancel</button>
                            </div>
                          </div>
                        )}

                        {/* Document list */}
                        {ws.documents.length === 0 ? (
                          <p style={{ color: 'var(--fg-muted)', fontSize: 13, padding: '8px 0' }}>No documents yet.</p>
                        ) : (
                          <table style={{ fontSize: 13 }}>
                            <thead>
                              <tr>
                                <th>Title</th>
                                <th>Type</th>
                                <th>Status</th>
                                <th>Action</th>
                              </tr>
                            </thead>
                            <tbody>
                              {ws.documents.map(doc => (
                                <tr key={doc.id}>
                                  <td style={{ fontWeight: 500 }}>{doc.title}</td>
                                  <td><span className="badge">{doc.document_type}</span></td>
                                  <td>
                                    <span className={`badge ${doc.status === 'Signed off' ? '' : doc.status === 'Under review' ? 'badge-warning' : ''}`}>
                                      {doc.status}
                                    </span>
                                  </td>
                                  <td>
                                    <select
                                      value={doc.status}
                                      onChange={e => updateDocStatus(doc.id, e.target.value as DocumentStatus)}
                                      style={{ fontSize: 12, padding: '4px 8px' }}
                                    >
                                      {['Draft', 'Prepared', 'Under review', 'Signed off'].map(s => (
                                        <option key={s} value={s}>{s}</option>
                                      ))}
                                    </select>
                                  </td>
                                </tr>
                              ))}
                            </tbody>
                          </table>
                        )}
                      </div>
                    )}
                  </div>
                )
              })}
            </div>
          </div>
        ))
      )}
    </div>
  )
}
