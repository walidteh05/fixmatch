


SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


CREATE SCHEMA IF NOT EXISTS "public";


ALTER SCHEMA "public" OWNER TO "pg_database_owner";


COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE OR REPLACE FUNCTION "public"."addresses_set_updated_at"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
begin
  new.updated_at := pg_catalog.now();
  return new;
end;
$$;


ALTER FUNCTION "public"."addresses_set_updated_at"() OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."addresses" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "label" "text" NOT NULL,
    "recipient_name" "text" NOT NULL,
    "phone" "text" NOT NULL,
    "address_line" "text" NOT NULL,
    "subdistrict" "text" NOT NULL,
    "district" "text" NOT NULL,
    "province" "text" NOT NULL,
    "postal_code" "text" NOT NULL,
    "additional_details" "text",
    "is_default" boolean DEFAULT false NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "addresses_additional_details_check" CHECK ((("additional_details" IS NULL) OR ("char_length"("additional_details") <= 500))),
    CONSTRAINT "addresses_address_line_check" CHECK ((("char_length"("btrim"("address_line")) >= 1) AND ("char_length"("btrim"("address_line")) <= 300))),
    CONSTRAINT "addresses_district_check" CHECK ((("char_length"("btrim"("district")) >= 1) AND ("char_length"("btrim"("district")) <= 150))),
    CONSTRAINT "addresses_label_check" CHECK ((("char_length"("btrim"("label")) >= 1) AND ("char_length"("btrim"("label")) <= 50))),
    CONSTRAINT "addresses_phone_check" CHECK ((("char_length"("btrim"("phone")) >= 1) AND ("char_length"("btrim"("phone")) <= 30))),
    CONSTRAINT "addresses_postal_code_check" CHECK (("postal_code" ~ '^[0-9]{5}$'::"text")),
    CONSTRAINT "addresses_province_check" CHECK ((("char_length"("btrim"("province")) >= 1) AND ("char_length"("btrim"("province")) <= 150))),
    CONSTRAINT "addresses_recipient_name_check" CHECK ((("char_length"("btrim"("recipient_name")) >= 1) AND ("char_length"("btrim"("recipient_name")) <= 150))),
    CONSTRAINT "addresses_subdistrict_check" CHECK ((("char_length"("btrim"("subdistrict")) >= 1) AND ("char_length"("btrim"("subdistrict")) <= 150)))
);


ALTER TABLE "public"."addresses" OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."create_customer_address"("p_label" "text", "p_recipient_name" "text", "p_phone" "text", "p_address_line" "text", "p_subdistrict" "text", "p_district" "text", "p_province" "text", "p_postal_code" "text", "p_additional_details" "text" DEFAULT NULL::"text") RETURNS "public"."addresses"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_user_id uuid := address_private.current_auth_uid();
  v_has_address boolean;
  v_address public.addresses%rowtype;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_user_id::text, 0)
  );

  select exists (
    select 1 from public.addresses a where a.user_id = v_user_id
  ) into v_has_address;

  insert into public.addresses (
    user_id, label, recipient_name, phone, address_line,
    subdistrict, district, province, postal_code,
    additional_details, is_default
  )
  values (
    v_user_id, p_label, p_recipient_name, p_phone, p_address_line,
    p_subdistrict, p_district, p_province, p_postal_code,
    p_additional_details, not v_has_address
  )
  returning * into v_address;

  return v_address;
end;
$$;


ALTER FUNCTION "public"."create_customer_address"("p_label" "text", "p_recipient_name" "text", "p_phone" "text", "p_address_line" "text", "p_subdistrict" "text", "p_district" "text", "p_province" "text", "p_postal_code" "text", "p_additional_details" "text") OWNER TO "address_rpc_owner";


CREATE OR REPLACE FUNCTION "public"."delete_customer_address"("p_address_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_user_id uuid := address_private.current_auth_uid();
  v_was_default boolean;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_user_id::text, 0)
  );

  delete from public.addresses a
  where a.id = p_address_id and a.user_id = v_user_id
  returning a.is_default into v_was_default;

  if not found then
    raise exception 'Address not found or not owned by current user';
  end if;

  if v_was_default then
    update public.addresses a
    set is_default = true
    where a.id = (
      select remaining.id
      from public.addresses remaining
      where remaining.user_id = v_user_id
      order by remaining.created_at, remaining.id
      limit 1
    );
  end if;
end;
$$;


ALTER FUNCTION "public"."delete_customer_address"("p_address_id" "uuid") OWNER TO "address_rpc_owner";


CREATE OR REPLACE FUNCTION "public"."email_exists"("p_email" "text") RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
  v_normalized_email text;
BEGIN
  IF p_email IS NULL THEN
    RETURN false;
  END IF;

  v_normalized_email := pg_catalog.lower(pg_catalog.btrim(p_email));

  IF v_normalized_email = '' THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM auth.users AS u
    WHERE pg_catalog.lower(pg_catalog.btrim(u.email)) = v_normalized_email
  );
END;
$$;


ALTER FUNCTION "public"."email_exists"("p_email" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_customer_approved_technicians"() RETURNS TABLE("technician_profile_id" "uuid", "full_name" "text", "bio" "text", "service_area" "text", "years_experience" integer, "service_radius_km" integer, "category_names" "text"[], "category_slugs" "text"[])
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'pg_catalog'
    AS $$
BEGIN
  -- ต้องเป็นผู้ใช้งานที่ล็อกอินแล้ว
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT
    tp.profile_id,
    p.full_name,
    tp.bio,
    tp.service_area,
    tp.years_experience,
    tp.service_radius_km,
    COALESCE(cats.names, ARRAY[]::text[]),
    COALESCE(cats.slugs, ARRAY[]::text[])
  FROM public.technician_profiles AS tp
  INNER JOIN public.profiles AS p
    ON p.id = tp.profile_id
  LEFT JOIN LATERAL (
    SELECT
      array_agg(sc.name ORDER BY sc.name) AS names,
      array_agg(sc.slug ORDER BY sc.name) AS slugs
    FROM public.technician_service_categories AS tsc
    INNER JOIN public.service_categories AS sc
      ON sc.id = tsc.category_id
    WHERE tsc.technician_profile_id = tp.profile_id
      AND sc.is_active = true
  ) AS cats ON true
  WHERE tp.status = 'approved'
    AND p.role = 'technician'
  ORDER BY p.full_name;
END;
$$;


ALTER FUNCTION "public"."get_customer_approved_technicians"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_customer_approved_technicians_v2"() RETURNS TABLE("technician_profile_id" "uuid", "full_name" "text", "bio" "text", "service_area" "text", "years_experience" integer, "service_radius_km" integer, "category_names" "text"[], "category_slugs" "text"[])
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'pg_catalog'
    AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT
    tp.profile_id,
    p.full_name,
    tp.bio,
    tp.service_area,
    tp.years_experience,
    tp.service_radius_km,
    COALESCE(cats.names, ARRAY[]::text[]),
    COALESCE(cats.slugs, ARRAY[]::text[])
  FROM public.technician_profiles AS tp
  INNER JOIN public.profiles AS p
    ON p.id = tp.profile_id
  LEFT JOIN LATERAL (
    SELECT
      array_agg(sc.name ORDER BY sc.name) AS names,
      array_agg(sc.slug ORDER BY sc.name) AS slugs
    FROM public.technician_service_categories AS tsc
    INNER JOIN public.service_categories AS sc
      ON sc.id = tsc.category_id
    WHERE tsc.technician_profile_id = tp.profile_id
      AND sc.is_active = true
  ) AS cats ON true
  WHERE tp.status = 'approved'
    AND p.role = 'technician'
  ORDER BY p.full_name;
END;
$$;


ALTER FUNCTION "public"."get_customer_approved_technicians_v2"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."handle_new_user"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    user_role TEXT;
BEGIN
    -- Allow only customer or technician.
    -- Never allow admin registration.
    user_role := CASE
        WHEN NEW.raw_user_meta_data ->> 'role' = 'technician'
            THEN 'technician'
        ELSE 'customer'
    END;

    -- Create user profile
    INSERT INTO public.profiles (
        id,
        email,
        full_name,
        phone,
        role
    )
    VALUES (
        NEW.id,
        NEW.email,
        COALESCE(
            NULLIF(NEW.raw_user_meta_data ->> 'full_name', ''),
            'New User'
        ),
        NEW.raw_user_meta_data ->> 'phone',
        user_role
    );

    -- Create technician profile with pending status
    IF user_role = 'technician' THEN
        INSERT INTO public.technician_profiles (
            profile_id,
            years_experience,
            service_radius_km,
            service_area,
            bio,
            status
        )
        VALUES (
            NEW.id,
            COALESCE(
                NULLIF(NEW.raw_user_meta_data ->> 'years_experience', '')::INTEGER,
                0
            ),
            COALESCE(
                NULLIF(NEW.raw_user_meta_data ->> 'service_radius_km', '')::INTEGER,
                15
            ),
            NEW.raw_user_meta_data ->> 'service_area',
            NEW.raw_user_meta_data ->> 'bio',
            'pending'
        );
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."handle_new_user"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."is_approved_technician"("p_profile_id" "text") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'pg_catalog'
    AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.technician_profiles tp
    JOIN public.profiles p ON p.id = tp.profile_id
    WHERE tp.profile_id::text = p_profile_id
      AND tp.status = 'approved'
      AND p.role = 'technician'
  );
$$;


ALTER FUNCTION "public"."is_approved_technician"("p_profile_id" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."rls_auto_enable"() RETURNS "event_trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'pg_catalog'
    AS $$
DECLARE
  cmd record;
  tbl name;
BEGIN
  FOR cmd IN
    SELECT *
    FROM pg_event_trigger_ddl_commands()
    WHERE command_tag IN ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      AND object_type IN ('table','partitioned table')
  LOOP
     IF cmd.schema_name IS NOT NULL AND cmd.schema_name IN ('public') AND cmd.schema_name NOT IN ('pg_catalog','information_schema') AND cmd.schema_name NOT LIKE 'pg_toast%' AND cmd.schema_name NOT LIKE 'pg_temp%' THEN
      BEGIN
        SELECT c.relname INTO tbl FROM pg_catalog.pg_class c WHERE c.oid = cmd.objid;
        EXECUTE format('alter table if exists %I.%I enable row level security', cmd.schema_name, tbl);
        RAISE LOG 'rls_auto_enable: enabled RLS on %', cmd.object_identity;
      EXCEPTION
        WHEN OTHERS THEN
          RAISE LOG 'rls_auto_enable: failed to enable RLS on %', cmd.object_identity;
      END;
     ELSE
        RAISE LOG 'rls_auto_enable: skip % (either system schema or not in enforced list: %.)', cmd.object_identity, cmd.schema_name;
     END IF;
  END LOOP;
END;
$$;


ALTER FUNCTION "public"."rls_auto_enable"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."set_default_address"("p_address_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_user_id uuid := address_private.current_auth_uid();
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_user_id::text, 0)
  );

  update public.addresses a
  set is_default = false
  where a.user_id = v_user_id and a.is_default;

  update public.addresses a
  set is_default = true
  where a.id = p_address_id and a.user_id = v_user_id;

  if not found then
    raise exception 'Address not found or not owned by current user';
  end if;
end;
$$;


ALTER FUNCTION "public"."set_default_address"("p_address_id" "uuid") OWNER TO "address_rpc_owner";


CREATE TABLE IF NOT EXISTS "public"."profiles" (
    "id" "uuid" NOT NULL,
    "email" "text",
    "full_name" "text" NOT NULL,
    "phone" "text",
    "role" "text" DEFAULT 'customer'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "profiles_role_check" CHECK (("role" = ANY (ARRAY['customer'::"text", 'technician'::"text"])))
);


ALTER TABLE "public"."profiles" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."service_categories" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "name" "text" NOT NULL,
    "slug" "text" NOT NULL,
    "description" "text",
    "is_active" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."service_categories" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."technician_documents" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "technician_profile_id" "uuid" NOT NULL,
    "document_type" "text" NOT NULL,
    "file_path" "text" NOT NULL,
    "uploaded_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "technician_documents_document_type_check" CHECK (("document_type" = ANY (ARRAY['identity'::"text", 'certificate'::"text", 'portfolio'::"text"])))
);


ALTER TABLE "public"."technician_documents" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."technician_portfolio" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "technician_profile_id" "uuid" NOT NULL,
    "title" "text" NOT NULL,
    "description" "text",
    "category_id" "uuid",
    "image_paths" "text"[] DEFAULT '{}'::"text"[] NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "technician_portfolio_description_check" CHECK ((("description" IS NULL) OR ("char_length"("description") <= 1200))),
    CONSTRAINT "technician_portfolio_image_paths_check" CHECK (("cardinality"("image_paths") <= 10)),
    CONSTRAINT "technician_portfolio_title_check" CHECK ((("char_length"("title") >= 2) AND ("char_length"("title") <= 100)))
);


ALTER TABLE "public"."technician_portfolio" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."technician_profiles" (
    "profile_id" "uuid" NOT NULL,
    "years_experience" integer DEFAULT 0 NOT NULL,
    "service_radius_km" integer DEFAULT 15 NOT NULL,
    "service_area" "text",
    "bio" "text",
    "status" "text" DEFAULT 'pending'::"text" NOT NULL,
    "approved_at" timestamp with time zone,
    "rejected_reason" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "other_service_description" "text",
    "avatar_path" "text",
    CONSTRAINT "technician_profiles_service_radius_km_check" CHECK (("service_radius_km" > 0)),
    CONSTRAINT "technician_profiles_status_check" CHECK (("status" = ANY (ARRAY['pending'::"text", 'approved'::"text", 'rejected'::"text", 'suspended'::"text"]))),
    CONSTRAINT "technician_profiles_years_experience_check" CHECK (("years_experience" >= 0))
);


ALTER TABLE "public"."technician_profiles" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."technician_service_categories" (
    "technician_profile_id" "uuid" NOT NULL,
    "category_id" "uuid" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."technician_service_categories" OWNER TO "postgres";


ALTER TABLE ONLY "public"."addresses"
    ADD CONSTRAINT "addresses_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."service_categories"
    ADD CONSTRAINT "service_categories_name_key" UNIQUE ("name");



ALTER TABLE ONLY "public"."service_categories"
    ADD CONSTRAINT "service_categories_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."service_categories"
    ADD CONSTRAINT "service_categories_slug_key" UNIQUE ("slug");



ALTER TABLE ONLY "public"."technician_documents"
    ADD CONSTRAINT "technician_documents_file_path_key" UNIQUE ("file_path");



ALTER TABLE ONLY "public"."technician_documents"
    ADD CONSTRAINT "technician_documents_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."technician_portfolio"
    ADD CONSTRAINT "technician_portfolio_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."technician_profiles"
    ADD CONSTRAINT "technician_profiles_pkey" PRIMARY KEY ("profile_id");



ALTER TABLE ONLY "public"."technician_service_categories"
    ADD CONSTRAINT "technician_service_categories_pkey" PRIMARY KEY ("technician_profile_id", "category_id");



CREATE UNIQUE INDEX "addresses_one_default_per_user_idx" ON "public"."addresses" USING "btree" ("user_id") WHERE "is_default";



CREATE INDEX "addresses_user_id_idx" ON "public"."addresses" USING "btree" ("user_id");



CREATE INDEX "idx_technician_categories_category" ON "public"."technician_service_categories" USING "btree" ("category_id");



CREATE INDEX "idx_technician_documents_profile" ON "public"."technician_documents" USING "btree" ("technician_profile_id");



CREATE INDEX "idx_technician_portfolio_profile" ON "public"."technician_portfolio" USING "btree" ("technician_profile_id", "created_at" DESC);



CREATE INDEX "idx_technician_profiles_status" ON "public"."technician_profiles" USING "btree" ("status");



CREATE OR REPLACE TRIGGER "addresses_set_updated_at" BEFORE UPDATE ON "public"."addresses" FOR EACH ROW EXECUTE FUNCTION "public"."addresses_set_updated_at"();



ALTER TABLE ONLY "public"."addresses"
    ADD CONSTRAINT "addresses_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."profiles"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_id_fkey" FOREIGN KEY ("id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."technician_documents"
    ADD CONSTRAINT "technician_documents_technician_profile_id_fkey" FOREIGN KEY ("technician_profile_id") REFERENCES "public"."technician_profiles"("profile_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."technician_portfolio"
    ADD CONSTRAINT "technician_portfolio_category_id_fkey" FOREIGN KEY ("category_id") REFERENCES "public"."service_categories"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."technician_portfolio"
    ADD CONSTRAINT "technician_portfolio_technician_profile_id_fkey" FOREIGN KEY ("technician_profile_id") REFERENCES "public"."technician_profiles"("profile_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."technician_profiles"
    ADD CONSTRAINT "technician_profiles_profile_id_fkey" FOREIGN KEY ("profile_id") REFERENCES "public"."profiles"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."technician_service_categories"
    ADD CONSTRAINT "technician_service_categories_category_id_fkey" FOREIGN KEY ("category_id") REFERENCES "public"."service_categories"("id") ON DELETE RESTRICT;



ALTER TABLE ONLY "public"."technician_service_categories"
    ADD CONSTRAINT "technician_service_categories_technician_profile_id_fkey" FOREIGN KEY ("technician_profile_id") REFERENCES "public"."technician_profiles"("profile_id") ON DELETE CASCADE;



CREATE POLICY "Address RPC owner can delete caller addresses" ON "public"."addresses" FOR DELETE TO "address_rpc_owner" USING ((( SELECT "address_private"."current_auth_uid"() AS "current_auth_uid") = "user_id"));



CREATE POLICY "Address RPC owner can insert caller addresses" ON "public"."addresses" FOR INSERT TO "address_rpc_owner" WITH CHECK ((( SELECT "address_private"."current_auth_uid"() AS "current_auth_uid") = "user_id"));



CREATE POLICY "Address RPC owner can read caller addresses" ON "public"."addresses" FOR SELECT TO "address_rpc_owner" USING ((( SELECT "address_private"."current_auth_uid"() AS "current_auth_uid") = "user_id"));



CREATE POLICY "Address RPC owner can update caller addresses" ON "public"."addresses" FOR UPDATE TO "address_rpc_owner" USING ((( SELECT "address_private"."current_auth_uid"() AS "current_auth_uid") = "user_id")) WITH CHECK ((( SELECT "address_private"."current_auth_uid"() AS "current_auth_uid") = "user_id"));



CREATE POLICY "Anyone can view active categories" ON "public"."service_categories" FOR SELECT TO "authenticated", "anon" USING (("is_active" = true));



CREATE POLICY "Authenticated users can view active categories" ON "public"."service_categories" FOR SELECT TO "authenticated" USING (("is_active" = true));



CREATE POLICY "Portfolio owner and customers can view" ON "public"."technician_portfolio" FOR SELECT TO "authenticated" USING ((("technician_profile_id" = ( SELECT "auth"."uid"() AS "uid")) OR "public"."is_approved_technician"(("technician_profile_id")::"text")));



CREATE POLICY "Technicians can delete own documents" ON "public"."technician_documents" FOR DELETE TO "authenticated" USING (("technician_profile_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "Technicians can delete own portfolio" ON "public"."technician_portfolio" FOR DELETE TO "authenticated" USING (("technician_profile_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "Technicians can delete own service categories" ON "public"."technician_service_categories" FOR DELETE TO "authenticated" USING (("technician_profile_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "Technicians can insert own portfolio" ON "public"."technician_portfolio" FOR INSERT TO "authenticated" WITH CHECK (("technician_profile_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "Technicians can insert own service categories" ON "public"."technician_service_categories" FOR INSERT TO "authenticated" WITH CHECK ((("technician_profile_id" = ( SELECT "auth"."uid"() AS "uid")) AND (EXISTS ( SELECT 1
   FROM "public"."service_categories"
  WHERE (("service_categories"."id" = "technician_service_categories"."category_id") AND ("service_categories"."is_active" = true))))));



CREATE POLICY "Technicians can update own application" ON "public"."technician_profiles" FOR UPDATE TO "authenticated" USING (("profile_id" = ( SELECT "auth"."uid"() AS "uid"))) WITH CHECK (("profile_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "Technicians can update own portfolio" ON "public"."technician_portfolio" FOR UPDATE TO "authenticated" USING (("technician_profile_id" = ( SELECT "auth"."uid"() AS "uid"))) WITH CHECK (("technician_profile_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "Technicians can upload own documents" ON "public"."technician_documents" FOR INSERT TO "authenticated" WITH CHECK (("technician_profile_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "Technicians can view own application" ON "public"."technician_profiles" FOR SELECT TO "authenticated" USING (("profile_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "Technicians can view own documents" ON "public"."technician_documents" FOR SELECT TO "authenticated" USING (("technician_profile_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "Technicians can view own service categories" ON "public"."technician_service_categories" FOR SELECT TO "authenticated" USING (("technician_profile_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "Users can read their own addresses" ON "public"."addresses" FOR SELECT TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id"));



CREATE POLICY "Users can update own profile" ON "public"."profiles" FOR UPDATE TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "id")) WITH CHECK ((( SELECT "auth"."uid"() AS "uid") = "id"));



CREATE POLICY "Users can update their own addresses" ON "public"."addresses" FOR UPDATE TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id")) WITH CHECK ((( SELECT "auth"."uid"() AS "uid") = "user_id"));



CREATE POLICY "Users can view own profile" ON "public"."profiles" FOR SELECT TO "authenticated" USING (("id" = ( SELECT "auth"."uid"() AS "uid")));



ALTER TABLE "public"."addresses" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."profiles" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."service_categories" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."technician_documents" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."technician_portfolio" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."technician_profiles" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."technician_service_categories" ENABLE ROW LEVEL SECURITY;


GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";
GRANT USAGE ON SCHEMA "public" TO "address_rpc_owner";



REVOKE ALL ON FUNCTION "public"."addresses_set_updated_at"() FROM PUBLIC;



GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."addresses" TO "service_role";
GRANT SELECT ON TABLE "public"."addresses" TO "authenticated";
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE "public"."addresses" TO "address_rpc_owner";



GRANT UPDATE("label") ON TABLE "public"."addresses" TO "authenticated";



GRANT UPDATE("recipient_name") ON TABLE "public"."addresses" TO "authenticated";



GRANT UPDATE("phone") ON TABLE "public"."addresses" TO "authenticated";



GRANT UPDATE("address_line") ON TABLE "public"."addresses" TO "authenticated";



GRANT UPDATE("subdistrict") ON TABLE "public"."addresses" TO "authenticated";



GRANT UPDATE("district") ON TABLE "public"."addresses" TO "authenticated";



GRANT UPDATE("province") ON TABLE "public"."addresses" TO "authenticated";



GRANT UPDATE("postal_code") ON TABLE "public"."addresses" TO "authenticated";



GRANT UPDATE("additional_details") ON TABLE "public"."addresses" TO "authenticated";



REVOKE ALL ON FUNCTION "public"."create_customer_address"("p_label" "text", "p_recipient_name" "text", "p_phone" "text", "p_address_line" "text", "p_subdistrict" "text", "p_district" "text", "p_province" "text", "p_postal_code" "text", "p_additional_details" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_customer_address"("p_label" "text", "p_recipient_name" "text", "p_phone" "text", "p_address_line" "text", "p_subdistrict" "text", "p_district" "text", "p_province" "text", "p_postal_code" "text", "p_additional_details" "text") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."delete_customer_address"("p_address_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."delete_customer_address"("p_address_id" "uuid") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."email_exists"("p_email" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."email_exists"("p_email" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."get_customer_approved_technicians"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."get_customer_approved_technicians"() TO "authenticated";



REVOKE ALL ON FUNCTION "public"."get_customer_approved_technicians_v2"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."get_customer_approved_technicians_v2"() TO "authenticated";



REVOKE ALL ON FUNCTION "public"."is_approved_technician"("p_profile_id" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."is_approved_technician"("p_profile_id" "text") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."set_default_address"("p_address_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_default_address"("p_address_id" "uuid") TO "authenticated";



GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."profiles" TO "anon";
GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."profiles" TO "authenticated";
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."profiles" TO "service_role";



GRANT UPDATE("full_name") ON TABLE "public"."profiles" TO "authenticated";



GRANT UPDATE("phone") ON TABLE "public"."profiles" TO "authenticated";



GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."service_categories" TO "anon";
GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."service_categories" TO "authenticated";
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."service_categories" TO "service_role";



GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."technician_documents" TO "anon";
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."technician_documents" TO "authenticated";
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."technician_documents" TO "service_role";



GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."technician_portfolio" TO "service_role";
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE "public"."technician_portfolio" TO "authenticated";



GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."technician_profiles" TO "anon";
GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."technician_profiles" TO "authenticated";
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."technician_profiles" TO "service_role";



GRANT UPDATE("years_experience") ON TABLE "public"."technician_profiles" TO "authenticated";



GRANT UPDATE("service_radius_km") ON TABLE "public"."technician_profiles" TO "authenticated";



GRANT UPDATE("service_area") ON TABLE "public"."technician_profiles" TO "authenticated";



GRANT UPDATE("bio") ON TABLE "public"."technician_profiles" TO "authenticated";



GRANT UPDATE("other_service_description") ON TABLE "public"."technician_profiles" TO "authenticated";



GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."technician_service_categories" TO "anon";
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."technician_service_categories" TO "authenticated";
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."technician_service_categories" TO "service_role";



ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLES TO "service_role";







