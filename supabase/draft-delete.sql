-- Run once in Supabase SQL Editor before enabling draft deletion.
BEGIN;
CREATE OR REPLACE FUNCTION public.proa_delete_draft(p_version uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE pid uuid; v public.protocol_versions%ROWTYPE;
BEGIN
 IF NOT proa_private.is_admin() THEN RAISE EXCEPTION 'Acceso denegado'; END IF;
 SELECT protocol_id INTO pid FROM public.protocol_versions WHERE id=p_version;
 IF pid IS NULL THEN RAISE EXCEPTION 'Versión no encontrada'; END IF;
 PERFORM 1 FROM public.protocols WHERE id=pid FOR UPDATE;
 SELECT * INTO v FROM public.protocol_versions WHERE id=p_version FOR UPDATE;
 IF NOT FOUND OR v.status IS DISTINCT FROM 'draft' OR v.published_at IS NOT NULL THEN
  RAISE EXCEPTION 'Solo se pueden eliminar borradores nunca publicados';
 END IF;
 DELETE FROM public.protocol_sections WHERE version_id=p_version;
 DELETE FROM public.protocol_versions WHERE id=p_version;
 -- No Storage deletion: another edition can reference the same PDF.
 IF NOT EXISTS (SELECT 1 FROM public.protocol_versions WHERE protocol_id=pid) THEN
  DELETE FROM public.protocols WHERE id=pid;
 END IF;
END; $$;
REVOKE ALL ON FUNCTION public.proa_delete_draft(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.proa_delete_draft(uuid) TO authenticated;
COMMIT;
NOTIFY pgrst, 'reload schema';
SELECT 'Eliminación de borradores instalada. Archivos PDF conservados. Acceso público sin cambios.' AS resultado;
