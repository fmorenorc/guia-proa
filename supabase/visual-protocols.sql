BEGIN;
ALTER TABLE public.protocol_sections ADD COLUMN IF NOT EXISTS content jsonb NOT NULL DEFAULT '[]'::jsonb;

CREATE OR REPLACE FUNCTION public.proa_is_admin()
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=''
AS $$ SELECT proa_private.is_admin(); $$;
REVOKE ALL ON FUNCTION public.proa_is_admin() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.proa_is_admin() TO authenticated;

CREATE OR REPLACE FUNCTION public.proa_save_draft(
 p_protocol uuid, p_title text, p_description text, p_category text,
 p_population text, p_edition text, p_document_date date, p_approval_date date,
 p_review_date date, p_pdf_path text, p_keywords text[], p_sections jsonb
) RETURNS uuid LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE pid uuid; vid uuid; sec jsonb; i integer:=0;
BEGIN
 IF NOT proa_private.is_admin() THEN RAISE EXCEPTION 'Acceso denegado'; END IF;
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
 IF NOT EXISTS(SELECT 1 FROM storage.objects WHERE bucket_id='protocolos' AND name=v.pdf_path)
 THEN RAISE EXCEPTION 'PDF no encontrado'; END IF;
 UPDATE public.protocol_versions SET status='archived' WHERE protocol_id=pid AND status='published';
 UPDATE public.protocol_versions SET status='published', published_at=now() WHERE id=p_version;
END; $$;
REVOKE ALL ON FUNCTION public.proa_publish(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.proa_publish(uuid) TO authenticated;
COMMIT;
SELECT 'Consulta interactiva instalada' AS resultado;