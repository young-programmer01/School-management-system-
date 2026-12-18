

-- =====================================================
-- SCHOOL MANAGEMENT SYSTEM
-- STAGE 1: CORE DATABASE FOUNDATION
-- =====================================================

-- 1. SCHOOL SETTINGS
CREATE TABLE IF NOT EXISTS public.school_settings (
    id boolean PRIMARY KEY DEFAULT true CHECK (id = true),
    school_name text NOT NULL DEFAULT
      'Sule Yahaya Hamma Government Junior Secondary Islamic School, Co-Exist Garko',
    address text,
    phone text,
    email text,
    motto text,
    description text,
    logo_path text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- 2. USER PROFILES
-- Each profile belongs to an authenticated Supabase user.
CREATE TABLE IF NOT EXISTS public.profiles (
    id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    full_name text NOT NULL,
    phone text,
    photo_path text,
    account_status text NOT NULL DEFAULT 'pending'
      CHECK (account_status IN ('pending', 'active', 'suspended')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- 3. OFFICIAL RESPONSIBILITIES
CREATE TABLE IF NOT EXISTS public.role_catalog (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    role_code text NOT NULL UNIQUE,
    role_name text NOT NULL,
    description text,
    is_system_role boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO public.role_catalog
    (role_code, role_name, description, is_system_role)
VALUES
    ('admin', 'Administrator', 'School system administrator', true),
    ('teacher', 'Teacher', 'Teaching staff', true),
    ('class_master', 'Class Master', 'Assigned class management responsibility', true),
    ('exam_officer', 'Exam Officer', 'Examination and BECE responsibilities', true),
    ('student', 'Student', 'Registered student account', true)
ON CONFLICT (role_code) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.user_role_assignments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    role_id uuid NOT NULL REFERENCES public.role_catalog(id),
    assigned_by uuid REFERENCES public.profiles(id),
    assigned_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, role_id)
);

-- 4. ACADEMIC SESSIONS
CREATE TABLE IF NOT EXISTS public.academic_sessions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    session_name text NOT NULL UNIQUE,
    start_date date NOT NULL,
    end_date date NOT NULL,
    is_active boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (end_date >= start_date)
);

CREATE UNIQUE INDEX IF NOT EXISTS one_active_academic_session
ON public.academic_sessions (is_active)
WHERE is_active = true;

-- 5. ACADEMIC TERMS
CREATE TABLE IF NOT EXISTS public.academic_terms (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    session_id uuid NOT NULL REFERENCES public.academic_sessions(id),
    term_number smallint NOT NULL CHECK (term_number BETWEEN 1 AND 3),
    term_name text NOT NULL,
    start_date date,
    end_date date,
    is_active boolean NOT NULL DEFAULT false,
    results_published boolean NOT NULL DEFAULT false,
    UNIQUE (session_id, term_number),
    CHECK (
      start_date IS NULL OR end_date IS NULL
      OR end_date >= start_date
    )
);

CREATE UNIQUE INDEX IF NOT EXISTS one_active_term
ON public.academic_terms (is_active)
WHERE is_active = true;

-- 6. CLASSES AND ARMS
CREATE TABLE IF NOT EXISTS public.classes (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    class_name text NOT NULL,
    class_level smallint NOT NULL CHECK (class_level BETWEEN 1 AND 3),
    arm text NOT NULL DEFAULT 'A',
    description text,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (class_level, arm)
);

-- 7. SUBJECTS
CREATE TABLE IF NOT EXISTS public.subjects (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    subject_name text NOT NULL UNIQUE,
    subject_code text UNIQUE,
    description text,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now()
);

-- 8. SUBJECTS OFFERED BY EACH CLASS
CREATE TABLE IF NOT EXISTS public.class_subjects (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    class_id uuid NOT NULL REFERENCES public.classes(id),
    subject_id uuid NOT NULL REFERENCES public.subjects(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (class_id, subject_id)
);

-- 9. STUDENT RECORDS
CREATE TABLE IF NOT EXISTS public.students (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    admission_id text NOT NULL UNIQUE,
    full_name text NOT NULL,
    gender text NOT NULL
      CHECK (gender IN ('male', 'female')),
    date_of_birth date,
    photo_path text,
    linked_user_id uuid UNIQUE REFERENCES auth.users(id)
      ON DELETE SET NULL,
    student_status text NOT NULL DEFAULT 'active'
      CHECK (student_status IN (
        'active', 'transferred', 'graduated', 'unenrolled'
      )),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- 10. STUDENT CLASS ENROLMENT
-- Keeps historical class and session records.
CREATE TABLE IF NOT EXISTS public.student_enrollments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    student_id uuid NOT NULL REFERENCES public.students(id),
    class_id uuid NOT NULL REFERENCES public.classes(id),
    session_id uuid NOT NULL REFERENCES public.academic_sessions(id),
    enrollment_date date NOT NULL DEFAULT CURRENT_DATE,
    exit_date date,
    enrollment_status text NOT NULL DEFAULT 'active'
      CHECK (enrollment_status IN (
        'active', 'promoted', 'transferred', 'unenrolled', 'graduated'
      )),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (student_id, session_id),
    CHECK (exit_date IS NULL OR exit_date >= enrollment_date)
);

-- 11. TEACHER SUBJECT AND CLASS ASSIGNMENTS
CREATE TABLE IF NOT EXISTS public.teacher_assignments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    teacher_id uuid NOT NULL REFERENCES public.profiles(id),
    class_id uuid NOT NULL REFERENCES public.classes(id),
    subject_id uuid NOT NULL REFERENCES public.subjects(id),
    session_id uuid NOT NULL REFERENCES public.academic_sessions(id),
    assigned_by uuid REFERENCES public.profiles(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (teacher_id, class_id, subject_id, session_id)
);

-- 12. CLASS MASTER ASSIGNMENTS
CREATE TABLE IF NOT EXISTS public.class_master_assignments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    teacher_id uuid NOT NULL REFERENCES public.profiles(id),
    class_id uuid NOT NULL REFERENCES public.classes(id),
    session_id uuid NOT NULL REFERENCES public.academic_sessions(id),
    assigned_by uuid REFERENCES public.profiles(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (class_id, session_id)
);

-- 13. AUDIT LOGS
CREATE TABLE IF NOT EXISTS public.audit_logs (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    actor_user_id uuid REFERENCES public.profiles(id)
      ON DELETE SET NULL,
    action text NOT NULL,
    entity_type text NOT NULL,
    entity_id uuid,
    details jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now()
);

-- 14. PERFORMANCE INDEXES
CREATE INDEX IF NOT EXISTS idx_profiles_status
ON public.profiles(account_status);

CREATE INDEX IF NOT EXISTS idx_user_roles_user
ON public.user_role_assignments(user_id);

CREATE INDEX IF NOT EXISTS idx_enrollments_student
ON public.student_enrollments(student_id);

CREATE INDEX IF NOT EXISTS idx_enrollments_class_session
ON public.student_enrollments(class_id, session_id);

CREATE INDEX IF NOT EXISTS idx_teacher_assignments_teacher
ON public.teacher_assignments(teacher_id, session_id);

CREATE INDEX IF NOT EXISTS idx_class_master_teacher
ON public.class_master_assignments(teacher_id, session_id);

CREATE INDEX IF NOT EXISTS idx_audit_logs_created
ON public.audit_logs(created_at DESC);

-- 15. ENABLE ROW LEVEL SECURITY ON ALL TABLES
ALTER TABLE public.school_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.role_catalog ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_role_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.academic_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.academic_terms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.classes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subjects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.class_subjects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.students ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_enrollments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teacher_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.class_master_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;

-- FOUNDATION COMPLETE
SELECT 'Stage 1 database foundation created successfully' AS result;
  
