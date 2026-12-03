BEGIN;
ALTER TABLE public.protocol_sections ADD COLUMN IF NOT EXISTS content jsonb NOT NULL DEFAULT '[]'::jsonb;
ALTER TABLE public.protocol_versions ADD COLUMN IF NOT EXISTS visual_reviewed_at timestamptz;
CREATE OR REPLACE FUNCTION proa_private.validate_sections(p_sections jsonb)
RETURNS void LANGUAGE plpgsql SET search_path='' AS $$
DECLARE s jsonb; b jsonb;
BEGIN
 IF p_sections IS NULL OR jsonb_typeof(p_sections)<>'array' OR jsonb_array_length(p_sections)>60 THEN RAISE EXCEPTION 'Índice no válido'; END IF;
 FOR s IN SELECT value FROM jsonb_array_elements(p_sections) LOOP
 IF coalesce(length(trim(s->>'title')),0) NOT BETWEEN 1 AND 250 OR coalesce(s->>'page_number','') !~ '^[1-9][0-9]{0,3}$' THEN RAISE EXCEPTION 'Apartado no válido'; END IF;
 IF s ? 'content' THEN
 IF jsonb_typeof(s->'content')<>'array' OR jsonb_array_length(s->'content')>30 THEN RAISE EXCEPTION 'Bloques no válidos'; END IF;
 FOR b IN SELECT value FROM jsonb_array_elements(s->'content') LOOP
 IF jsonb_typeof(b->'heading') IS DISTINCT FROM 'string' OR jsonb_typeof(b->'text') IS DISTINCT FROM 'string' OR length(b->>'heading') NOT BETWEEN 1 AND 250 OR length(b->>'text') NOT BETWEEN 1 AND 15000 THEN RAISE EXCEPTION 'Bloque no válido'; END IF;
 END LOOP; END IF;
 END LOOP;
END; $$;
REVOKE ALL ON FUNCTION proa_private.validate_sections(jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION proa_private.validate_sections(jsonb) TO authenticated;
CREATE OR REPLACE FUNCTION public.proa_save_draft(
 p_protocol uuid, p_title text, p_description text, p_category text,
 p_population text, p_edition text, p_document_date date, p_approval_date date,
 p_review_date date, p_pdf_path text, p_keywords text[], p_sections jsonb
) RETURNS uuid LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE pid uuid; vid uuid; sec jsonb; i integer:=0;
BEGIN
 IF NOT proa_private.is_admin() THEN RAISE EXCEPTION 'Acceso denegado'; END IF;
 PERFORM proa_private.validate_sections(p_sections);
 IF NOT EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id='protocolos' AND name=p_pdf_path)
 THEN RAISE EXCEPTION 'No existe el PDF cargado'; END IF;
 IF p_protocol IS NULL THEN
  INSERT INTO public.protocols(title,description,category_id,population)
  VALUES (p_title,p_description,p_category,p_population) RETURNING id INTO pid;
 ELSE
  SELECT id INTO pid FROM public.protocols WHERE id=p_protocol FOR UPDATE;
  IF pid IS NULL THEN RAISE EXCEPTION 'Protocolo no encontrado'; END IF;
 END IF;
 INSERT INTO public.protocol_versions(protocol_id,edition,document_date,approval_date,review_date,pdf_path,keywords)
 VALUES(pid,p_edition,p_document_date,p_approval_date,p_review_date,p_pdf_path,p_keywords)
 RETURNING id INTO vid;
 FOR sec IN SELECT value FROM jsonb_array_elements(p_sections) LOOP
  i:=i+1;
  INSERT INTO public.protocol_sections(version_id,title,page_number,sort_order,content)
  VALUES(vid,sec->>'title',(sec->>'page_number')::integer,i,COALESCE(sec->'content','[]'::jsonb));
 END LOOP;
 RETURN vid;
END; $$;
REVOKE ALL ON FUNCTION public.proa_save_draft(uuid,text,text,text,text,text,date,date,date,text,text[],jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.proa_save_draft(uuid,text,text,text,text,text,date,date,date,text,text[],jsonb) TO authenticated;


CREATE OR REPLACE FUNCTION public.proa_set_visual(p_version uuid,p_sections jsonb)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE s jsonb; i int:=0; st text;
BEGIN
 IF NOT proa_private.is_admin() THEN RAISE EXCEPTION 'Acceso denegado'; END IF;
 SELECT status INTO st FROM public.protocol_versions WHERE id=p_version FOR UPDATE;
 IF st IS DISTINCT FROM 'draft' THEN RAISE EXCEPTION 'Solo se pueden modificar borradores'; END IF;
 PERFORM proa_private.validate_sections(p_sections);
 DELETE FROM public.protocol_sections WHERE version_id=p_version;
 FOR s IN SELECT value FROM jsonb_array_elements(p_sections) LOOP
 i:=i+1;
 INSERT INTO public.protocol_sections(version_id,title,page_number,sort_order,content)
 VALUES(p_version,s->>'title',(s->>'page_number')::int,i,coalesce(s->'content','[]'::jsonb));
 END LOOP;
 UPDATE public.protocol_versions SET visual_reviewed_at=NULL WHERE id=p_version;
END; $$;
REVOKE ALL ON FUNCTION public.proa_set_visual(uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.proa_set_visual(uuid,jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.proa_review_visual(p_version uuid)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
BEGIN
 IF NOT proa_private.is_admin() THEN RAISE EXCEPTION 'Acceso denegado'; END IF;
 UPDATE public.protocol_versions SET visual_reviewed_at=now() WHERE id=p_version AND status='draft';
 IF NOT FOUND THEN RAISE EXCEPTION 'Solo se pueden revisar borradores'; END IF;
END; $$;
REVOKE ALL ON FUNCTION public.proa_review_visual(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.proa_review_visual(uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.proa_publish(p_version uuid)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE pid uuid; v public.protocol_versions%ROWTYPE;
BEGIN
 IF NOT proa_private.is_admin() THEN RAISE EXCEPTION 'Acceso denegado'; END IF;
 SELECT protocol_id INTO pid FROM public.protocol_versions WHERE id=p_version;
 IF pid IS NULL THEN RAISE EXCEPTION 'Versión no encontrada'; END IF;
 PERFORM 1 FROM public.protocols WHERE id=pid FOR UPDATE;
 SELECT * INTO v FROM public.protocol_versions WHERE id=p_version FOR UPDATE;
 IF v.status <> 'draft' OR v.approval_date IS NULL OR v.pdf_path IS NULL
 THEN RAISE EXCEPTION 'Se requiere borrador, PDF y fecha de aprobación'; END IF;
 IF v.visual_reviewed_at IS NULL AND EXISTS (SELECT 1 FROM public.protocol_sections s WHERE s.version_id=p_version AND jsonb_array_length(coalesce(s.content,'[]'::jsonb))>0) THEN RAISE EXCEPTION 'Revisa y confirma la vista interactiva antes de publicar'; END IF;
 IF NOT EXISTS(SELECT 1 FROM storage.objects WHERE bucket_id='protocolos' AND name=v.pdf_path)
 THEN RAISE EXCEPTION 'PDF no encontrado'; END IF;
 UPDATE public.protocol_versions SET status='archived' WHERE protocol_id=pid AND status='published';
 UPDATE public.protocol_versions SET status='published', published_at=now() WHERE id=p_version;
END; $$;
REVOKE ALL ON FUNCTION public.proa_publish(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.proa_publish(uuid) TO authenticated;

COMMIT;
NOTIFY pgrst, 'reload schema';
SELECT 'Formato interactivo instalado. Acceso público sin cambios.' AS resultado;