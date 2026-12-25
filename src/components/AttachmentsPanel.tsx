import { useEffect, useState, useCallback, useRef } from 'react'
import { supabase } from '@/lib/supabase'

/**
 * AttachmentsPanel — reusable file upload and listing for any engagement tab.
 *
 * Usage:
 *   <AttachmentsPanel engagementId={123} tabRef="materiality" />
 *   <AttachmentsPanel engagementId={123} tabRef="planning-memo" />
 *
 * Files are stored in Supabase Storage bucket "engagement-documents" and
 * metadata is tracked in the engagement_documents table (migration 031).
 */

type TabRef = 'materiality' | 'planning-memo' | 'acceptance' | 'completion' | 'analytics' | 'general'
type DocStatus = 'Uploaded' | 'Under review' | 'Approved'

interface EngagementDocument {
  id: number
  engagement_id: number
  tab_ref: TabRef
  title: string
  description: string | null
  file_name: string
  file_path: string
  file_size: number | null
  file_type: string | null
  status: DocStatus
  uploaded_by: string | null
  created_at: string
  updated_at: string
}

interface Props {
  engagementId: number
  tabRef: TabRef
  label?: string        // defaults to "Attachments"
  maxFileSizeMB?: number // defaults to 10
}

const ALLOWED_TYPES = [
  'application/pdf',
  'image/png',
  'image/jpeg',
  'image/gif',
  'application/msword',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.ms-excel',
  'text/csv',
]

const ACCEPT = '.pdf,.png,.jpg,.jpeg,.gif,.doc,.docx,.xlsx,.xls,.csv'

function formatBytes(bytes: number | null): string {
  if (!bytes || bytes === 0) return '0 B'
  const units = ['B', 'KB', 'MB', 'GB']
  const i = Math.floor(Math.log(bytes) / Math.log(1024))
  return `${(bytes / Math.pow(1024, i)).toFixed(i > 0 ? 1 : 0)} ${units[i]}`
}

function fileIcon(mimeType: string | null): string {
  if (!mimeType) return '📄'
  if (mimeType.startsWith('image/')) return '🖼️'
  if (mimeType.includes('pdf')) return '📕'
  if (mimeType.includes('word') || mimeType.includes('document')) return '📝'
  if (mimeType.includes('sheet') || mimeType.includes('excel') || mimeType.includes('csv')) return '📊'
  return '📄'
}

const STATUS_COLORS: Record<DocStatus, string> = {
  Uploaded: 'var(--fg-muted)',
  'Under review': '#3b82f6',
  Approved: 'var(--accent)',
}

export function AttachmentsPanel({
  engagementId,
  tabRef,
  label = 'Attachments',
  maxFileSizeMB = 10,
}: Props) {
  const [docs, setDocs] = useState<EngagementDocument[]>([])
  const [loading, setLoading] = useState(true)
  const [uploading, setUploading] = useState(false)
  const [message, setMessage] = useState<string | null>(null)
  const [dragOver, setDragOver] = useState(false)
  const fileInputRef = useRef<HTMLInputElement>(null)

  // Fetch documents for this tab
  const fetchDocs = useCallback(async () => {
    const { data, error } = await (supabase.from as any)('engagement_documents')
      .select('*')
      .eq('engagement_id', engagementId)
      .eq('tab_ref', tabRef)
      .order('created_at', { ascending: false })

    if (!error && data) {
      setDocs(data as EngagementDocument[])
    }
    setLoading(false)
  }, [engagementId, tabRef])

  useEffect(() => { fetchDocs() }, [fetchDocs])

  // Upload handler
  async function handleUpload(files: FileList | File[]) {
    const fileArray = Array.from(files)
    if (fileArray.length === 0) return

    setUploading(true)
    setMessage(null)
    let successCount = 0
    let errorMsg = ''

    for (const file of fileArray) {
      // Validate type
      if (!ALLOWED_TYPES.includes(file.type)) {
        errorMsg = `${file.name}: Unsupported file type. Use PDF, images, Word, or Excel.`
        continue
      }

      // Validate size
      if (file.size > maxFileSizeMB * 1024 * 1024) {
        errorMsg = `${file.name}: File exceeds ${maxFileSizeMB}MB limit.`
        continue
      }

      // Upload to Supabase Storage
      const timestamp = Date.now()
      const safeName = file.name.replace(/[^a-zA-Z0-9._-]/g, '_')
      const storagePath = `${engagementId}/${tabRef}/${timestamp}_${safeName}`

      const { error: uploadError } = await supabase.storage
        .from('engagement-documents')
        .upload(storagePath, file, {
          cacheControl: '3600',
          upsert: false,
        })

      if (uploadError) {
        errorMsg = `${file.name}: ${uploadError.message}`
        continue
      }

      // Insert metadata row
      const { error: insertError } = await (supabase.from as any)('engagement_documents')
        .insert({
          engagement_id: engagementId,
          tab_ref: tabRef,
          title: file.name.replace(/\.[^/.]+$/, ''), // filename without extension
          file_name: file.name,
          file_path: storagePath,
          file_size: file.size,
          file_type: file.type,
        })

      if (insertError) {
        errorMsg = `${file.name}: ${insertError.message}`
        continue
      }

      successCount++
    }

    if (successCount > 0) {
      setMessage(`${successCount} file${successCount > 1 ? 's' : ''} uploaded`)
      fetchDocs()
    }
    if (errorMsg) {
      setMessage(prev => prev ? `${prev}. ${errorMsg}` : `Error: ${errorMsg}`)
    }

    setUploading(false)
    // Clear file input
    if (fileInputRef.current) fileInputRef.current.value = ''
  }

  // Download handler
  async function handleDownload(doc: EngagementDocument) {
    const { data, error } = await supabase.storage
      .from('engagement-documents')
      .download(doc.file_path)

    if (error) {
      setMessage(`Error downloading: ${error.message}`)
      return
    }

    // Create download link
    const url = URL.createObjectURL(data)
    const a = document.createElement('a')
    a.href = url
    a.download = doc.file_name
    document.body.appendChild(a)
    a.click()
    document.body.removeChild(a)
    URL.revokeObjectURL(url)
  }

  // Delete handler
  async function handleDelete(doc: EngagementDocument) {
    if (!window.confirm(`Delete "${doc.file_name}"? This cannot be undone.`)) return

    // Delete from storage
    await supabase.storage.from('engagement-documents').remove([doc.file_path])

    // Delete metadata
    const { error } = await (supabase.from as any)('engagement_documents')
      .delete()
      .eq('id', doc.id)

    if (error) {
      setMessage(`Error: ${error.message}`)
    } else {
      setMessage('File deleted')
      fetchDocs()
    }
  }

  // Status update handler
  async function handleStatusChange(doc: EngagementDocument, newStatus: DocStatus) {
    const { error } = await (supabase.from as any)('engagement_documents')
      .update({ status: newStatus, updated_at: new Date().toISOString() })
      .eq('id', doc.id)

    if (error) {
      setMessage(`Error: ${error.message}`)
    } else {
      fetchDocs()
    }
  }

  // Drag and drop
  function handleDragOver(e: React.DragEvent) {
    e.preventDefault()
    setDragOver(true)
  }

  function handleDragLeave(e: React.DragEvent) {
    e.preventDefault()
    setDragOver(false)
  }

  function handleDrop(e: React.DragEvent) {
    e.preventDefault()
    setDragOver(false)
    if (e.dataTransfer.files.length > 0) {
      handleUpload(e.dataTransfer.files)
    }
  }

  return (
    <div className="card" style={{ marginTop: 24 }}>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 16 }}>
        <h3 style={{ margin: 0 }}>
          {label}
          {docs.length > 0 && (
            <span style={{
              marginLeft: 8,
              fontSize: 12,
              color: 'var(--fg-muted)',
              fontWeight: 400,
            }}>
              ({docs.length})
            </span>
          )}
        </h3>
      </div>

      {/* Message */}
      {message && (
        <div style={{
          marginBottom: 12,
          padding: '8px 12px',
          borderRadius: 'var(--radius)',
          background: message.startsWith('Error') ? 'var(--danger-bg)' : 'var(--accent-bg)',
          fontSize: 13,
          display: 'flex',
          justifyContent: 'space-between',
          alignItems: 'center',
        }}>
          <span>{message}</span>
          <button
            onClick={() => setMessage(null)}
            style={{ background: 'none', border: 'none', color: 'inherit', cursor: 'pointer', fontSize: 16, padding: 0, lineHeight: 1 }}
          >
            ×
          </button>
        </div>
      )}

      {/* Upload area */}
      <div
        onDragOver={handleDragOver}
        onDragLeave={handleDragLeave}
        onDrop={handleDrop}
        style={{
          border: `2px dashed ${dragOver ? 'var(--accent)' : 'var(--border)'}`,
          borderRadius: 'var(--radius)',
          padding: '20px 16px',
          textAlign: 'center',
          marginBottom: docs.length > 0 ? 16 : 0,
          cursor: 'pointer',
          transition: 'border-color 0.2s, background 0.2s',
          background: dragOver ? 'var(--accent-bg)' : 'transparent',
        }}
        onClick={() => fileInputRef.current?.click()}
      >
        <input
          ref={fileInputRef}
          type="file"
          multiple
          accept={ACCEPT}
          style={{ display: 'none' }}
          onChange={e => e.target.files && handleUpload(e.target.files)}
        />
        {uploading ? (
          <div style={{ color: 'var(--accent)', fontSize: 14 }}>Uploading...</div>
        ) : (
          <>
            <div style={{ fontSize: 24, marginBottom: 4 }}>📎</div>
            <div style={{ fontSize: 14, color: 'var(--fg-muted)' }}>
              Drop files here or <span style={{ color: 'var(--accent)', textDecoration: 'underline' }}>browse</span>
            </div>
            <div style={{ fontSize: 11, color: 'var(--fg-muted)', marginTop: 4 }}>
              PDF, Word, Excel, images · Max {maxFileSizeMB}MB per file
            </div>
          </>
        )}
      </div>

      {/* File list */}
      {loading ? (
        <div style={{ color: 'var(--fg-muted)', fontSize: 13, padding: 8 }}>Loading attachments...</div>
      ) : docs.length > 0 ? (
        <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
          {docs.map(doc => (
            <div
              key={doc.id}
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: 12,
                padding: '10px 12px',
                borderRadius: 'var(--radius)',
                background: 'var(--bg-raised)',
                border: '1px solid var(--border)',
              }}
            >
              {/* Icon */}
              <span style={{ fontSize: 20, flexShrink: 0 }}>{fileIcon(doc.file_type)}</span>

              {/* Info */}
              <div style={{ flex: 1, minWidth: 0 }}>
                <div style={{
                  fontSize: 14,
                  fontWeight: 500,
                  overflow: 'hidden',
                  textOverflow: 'ellipsis',
                  whiteSpace: 'nowrap',
                }}>
                  {doc.file_name}
                </div>
                <div style={{ fontSize: 11, color: 'var(--fg-muted)', display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                  <span>{formatBytes(doc.file_size)}</span>
                  <span>·</span>
                  <span>{new Date(doc.created_at).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })}</span>
                </div>
              </div>

              {/* Status badge */}
              <select
                value={doc.status}
                onChange={e => handleStatusChange(doc, e.target.value as DocStatus)}
                style={{
                  fontSize: 11,
                  padding: '2px 6px',
                  borderRadius: 4,
                  border: '1px solid var(--border)',
                  background: `${STATUS_COLORS[doc.status]}15`,
                  color: STATUS_COLORS[doc.status],
                  cursor: 'pointer',
                  fontWeight: 600,
                }}
              >
                <option value="Uploaded">Uploaded</option>
                <option value="Under review">Under review</option>
                <option value="Approved">Approved</option>
              </select>

              {/* Actions */}
              <div style={{ display: 'flex', gap: 4, flexShrink: 0 }}>
                <button
                  onClick={() => handleDownload(doc)}
                  title="Download"
                  style={{
                    background: 'none',
                    border: '1px solid var(--border)',
                    borderRadius: 4,
                    padding: '4px 8px',
                    cursor: 'pointer',
                    fontSize: 13,
                    color: 'var(--fg)',
                  }}
                >
                  ⬇
                </button>
                <button
                  onClick={() => handleDelete(doc)}
                  title="Delete"
                  style={{
                    background: 'none',
                    border: '1px solid var(--border)',
                    borderRadius: 4,
                    padding: '4px 8px',
                    cursor: 'pointer',
                    fontSize: 13,
                    color: '#ef4444',
                  }}
                >
                  ✕
                </button>
              </div>
            </div>
          ))}
        </div>
      ) : null}
    </div>
  )
}
