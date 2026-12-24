import { useEffect } from 'react'
import { supabase } from '@/lib/supabase'

/**
 * Subscribe to Supabase Realtime changes on a table.
 * When any INSERT, UPDATE or DELETE happens, the callback fires.
 * This keeps the UI live without polling.
 */
export function useRealtimeSubscription(
  table: string,
  onChange: () => void,
  filter?: string
) {
  useEffect(() => {
    const channel = supabase
      .channel(`${table}-changes`)
      .on(
        'postgres_changes',
        {
          event: '*',
          schema: 'public',
          table,
          ...(filter ? { filter } : {}),
        },
        () => onChange()
      )
      .subscribe()

    return () => {
      supabase.removeChannel(channel)
    }
  }, [table, onChange, filter])
}
