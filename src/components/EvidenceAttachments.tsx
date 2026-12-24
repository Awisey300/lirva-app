import { useEffect, useState, useRef } from 'react'
import { supabase } from '@/lib/supabase'
import type { EvidenceAttachment } from '@/types/database'

interface Props {
  engagementId: number
  sourceTable: string
  sourceId: number
}

export function EvidenceAttachments({ engagementId, sourceTable, sourceId }: Props) {
  const [attachments, setAttachments] = useState<EvidenceAttachment[]>([])
  const [uploading, setUploading] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const fileRef = useRef<HTMLInputElement>(null)

  async function fetchAttachments() {
    const { data } = await supabase
      .from('evidence_attachments')
      .select('*')
      .eq('source_table', sourceTable)
      .eq('source_id', sourceId)
      .order('uploaded_at', { ascending: false })
    if (data) setAttachments(data)
  }

  useEffect(() => { fetchAttachments() }, [sourceTable, sourceId])

  async function handleUpload(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0]
    if (!file) return

    setUploading(true)
    setError(null)

    // Upload to Supabase Storage
    const path = `${engagementId}/${sourceTable}/${sourceId}/${Date.now()}_${file.name}`
    const { error: uploadErr } = await supabase.storage
      .from('evidence')
      .upload(path, file)

    if (uploadErr) {
      setError(`Upload failed: ${uploadErr.message}`)
      setUploading(false)
      return
    }

    // Create the attachment record
    const { data: { user } } = await supabase.auth.getUser()
    const { error: insertErr } = await supabase.from('evidence_attachments').insert({
      engagement_id: engagementId,
      source_table: sourceTable,
      source_id: sourceId,
      file_name: file.name,
      file_path: path,
      file_size: file.size,
      mime_type: file.type || null,
      uploaded_by: user?.id ?? '',
    })

    if (insertErr) {
      setError(`Record failed: ${insertErr.message}`)
    }

    setUploading(false)
    if (fileRef.current) fileRef.current.value = ''
    fetchAttachments()
  }

  async function handleDownload(att: EvidenceAttachment) {
    const { data, error: dlErr } = await supabase.storage
      .from('evidence')
      .download(att.file_path)

    if (dlErr || !data) {
      setError(`Download failed: ${dlErr?.message}`)
      return
    }

    // Create a download link
    const url = URL.createObjectURL(data)
    const a = document.createElement('a')
    a.href = url
    a.download = att.file_name
    a.click()
    URL.revokeObjectURL(url)
  }

  async function handleDelete(att: EvidenceAttachment) {
    if (!confirm(`Remove "${att.file_name}"?`)) return

    // Delete from storage
    await supabase.storage.from('evidence').remove([att.file_path])
    // Delete the record
    await supabase.from('evidence_attachments').delete().eq('id', att.id)
    fetchAttachments()
  }

  function formatSize(bytes: number | null) {
    if (!bytes) return ''
    if (bytes < 1024) return `${bytes} B`
    if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(0)} KB`
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`
  }

  return (
    <div style={{ marginTop: 6 }}>
      {/* Existing attachments */}
      {attachments.length > 0 && (
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginBottom: 6 }}>
          {attachments.map(att => (
            <div key={att.id} style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 6,
              padding: '3px 8px',
              background: 'var(--accent-bg)',
              borderRadius: 'var(--radius)',
              fontSize: 12,
            }}>
              <span
                style={{ cursor: 'pointer', color: 'var(--accent)', textDecoration: 'underline' }}
                onClick={() => handleDownload(att)}
                title={`Download ${att.file_name} (${formatSize(att.file_size)})`}
              >
                📎 {att.file_name}
              </span>
              <span style={{ color: 'var(--fg-muted)' }}>{formatSize(att.file_size)}</span>
              <button
                onClick={() => handleDelete(att)}
                style={{
                  background: 'none',
                  border: 'none',
                  color: 'var(--danger)',
                  cursor: 'pointer',
                  padding: 0,
                  fontSize: 14,
                  lineHeight: 1,
                }}
                title="Remove"
              >
                ×
              </button>
            </div>
          ))}
        </div>
      )}

      {/* Upload button */}
      <label style={{
        display: 'inline-flex',
        alignItems: 'center',
        gap: 4,
        padding: '3px 8px',
        fontSize: 12,
        color: 'var(--fg-muted)',
        border: '1px dashed var(--border)',
        borderRadius: 'var(--radius)',
        cursor: uploading ? 'wait' : 'pointer',
        opacity: uploading ? 0.6 : 1,
      }}>
        <input
          ref={fileRef}
          type="file"
          onChange={handleUpload}
          disabled={uploading}
          style={{ display: 'none' }}
        />
        {uploading ? 'Uploading...' : '+ Attach evidence'}
      </label>

      {error && (
        <span style={{ display: 'block', color: 'var(--danger)', fontSize: 11, marginTop: 4 }}>
          {error}
        </span>
      )}
    </div>
  )
}
