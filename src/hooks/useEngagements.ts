import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import type { Engagement, Entity, AuditTemplate } from '@/types/database'

interface EngagementWithJoins extends Engagement {
  entity: Entity
  template: AuditTemplate
}

export function useEngagements() {
  const [engagements, setEngagements] = useState<EngagementWithJoins[]>([])
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState<string | null>(null)

  const fetch = useCallback(async () => {
    setLoading(true)
    const { data, error: err } = await supabase
      .from('engagements')
      .select(`
        *,
        entity:entities (*),
        template:audit_templates (*)
      `)
      .order('report_date', { ascending: true })

    if (err) {
      setError(err.message)
    } else {
      setEngagements((data as unknown as EngagementWithJoins[]) ?? [])
      setError(null)
    }
    setLoading(false)
  }, [])

  useEffect(() => { fetch() }, [fetch])

  return { engagements, loading, error, refetch: fetch }
}

export function useEngagement(id: number | null) {
  const [engagement, setEngagement] = useState<EngagementWithJoins | null>(null)
  const [loading, setLoading] = useState(true)

  useEffect(() => {
    if (!id) { setLoading(false); return }

    async function load() {
      const { data } = await supabase
        .from('engagements')
        .select(`
          *,
          entity:entities (*),
          template:audit_templates (*)
        `)
        .eq('id', id!)
        .single()

      setEngagement((data as unknown as EngagementWithJoins) ?? null)
      setLoading(false)
    }
    load()
  }, [id])

  return { engagement, loading }
}
