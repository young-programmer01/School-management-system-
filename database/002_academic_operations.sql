

-- ==========================================================
-- SCHOOL MANAGEMENT SYSTEM
-- STAGE 2: ACADEMIC OPERATIONS AND SCHOOL ACTIVITIES
-- ==========================================================

-- 1. DAILY ATTENDANCE
CREATE TABLE IF NOT EXISTS public.attendance (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    student_id uuid NOT NULL REFERENCES public.students(id),
    class_id uuid NOT NULL REFERENCES public.classes(id),
    session_id uuid NOT NULL REFERENCES public.academic_sessions(id),
    attendance_date date NOT NULL,
    status text NOT NULL CHECK (status IN ('present', 'absent')),
    marked_by uuid NOT NULL REFERENCES public.profiles(id),
    modified_by uuid REFERENCES public.profiles(id),
    notes text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (student_id, attendance_date)
);

CREATE INDEX IF NOT EXISTS idx_attendance_class_date
ON public.attendance(class_id, attendance_date);

CREATE INDEX IF NOT EXISTS idx_attendance_student_date
ON public.attendance(student_id, attendance_date DESC);


-- 2. ASSESSMENT COMPONENTS
-- Examples: Test 1, Test 2, Assignment 1, Examination.
CREATE TABLE IF NOT EXISTS public.assessment_components (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    class_id uuid NOT NULL REFERENCES public.classes(id),
    subject_id uuid NOT NULL REFERENCES public.subjects(id),
    session_id uuid NOT NULL REFERENCES public.academic_sessions(id),
    term_id uuid NOT NULL REFERENCES public.academic_terms(id),
    component_name text NOT NULL,
    component_type text NOT NULL
      CHECK (component_type IN (
        'test', 'assignment', 'ca', 'examination'
      )),
    maximum_score numeric(7,2) NOT NULL CHECK (maximum_score > 0),
    display_order integer NOT NULL DEFAULT 1,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (class_id, subject_id, term_id, component_name)
);


-- 3. INDIVIDUAL ASSESSMENTS
CREATE TABLE IF NOT EXISTS public.assessments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    component_id uuid NOT NULL
      REFERENCES public.assessment_components(id),
    assessment_title text NOT NULL,
    assessment_date date,
    maximum_score numeric(7,2) NOT NULL CHECK (maximum_score > 0),
    created_by uuid NOT NULL REFERENCES public.profiles(id),
    created_at timestamptz NOT NULL DEFAULT now()
);


-- 4. STUDENT SCORES
CREATE TABLE IF NOT EXISTS public.student_scores (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    assessment_id uuid NOT NULL REFERENCES public.assessments(id),
    student_id uuid NOT NULL REFERENCES public.students(id),
    score numeric(7,2) NOT NULL CHECK (score >= 0),
    entered_by uuid NOT NULL REFERENCES public.profiles(id),
    updated_by uuid REFERENCES public.profiles(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (assessment_id, student_id)
);


-- Validate scores against the assessment maximum.
CREATE OR REPLACE FUNCTION public.validate_student_score()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    allowed_score numeric(7,2);
BEGIN
    SELECT maximum_score
    INTO allowed_score
    FROM public.assessments
    WHERE id = NEW.assessment_id;

    IF allowed_score IS NULL THEN
        RAISE EXCEPTION 'Assessment does not exist.';
    END IF;

    IF NEW.score > allowed_score THEN
        RAISE EXCEPTION
          'Score (%) cannot exceed maximum score (%).',
          NEW.score, allowed_score;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_student_score
ON public.student_scores;

CREATE TRIGGER trg_validate_student_score
BEFORE INSERT OR UPDATE ON public.student_scores
FOR EACH ROW EXECUTE FUNCTION public.validate_student_score();


-- 5. RESULT SUBMISSIONS
CREATE TABLE IF NOT EXISTS public.result_submissions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    teacher_id uuid NOT NULL REFERENCES public.profiles(id),
    class_id uuid NOT NULL REFERENCES public.classes(id),
    subject_id uuid NOT NULL REFERENCES public.subjects(id),
    session_id uuid NOT NULL REFERENCES public.academic_sessions(id),
    term_id uuid NOT NULL REFERENCES public.academic_terms(id),
    status text NOT NULL DEFAULT 'draft'
      CHECK (status IN (
        'draft', 'submitted', 'approved', 'rejected',
        'correction_requested', 'published'
      )),
    submitted_at timestamptz,
    reviewed_by uuid REFERENCES public.profiles(id),
    reviewed_at timestamptz,
    review_comment text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (teacher_id, class_id, subject_id, term_id)
);


-- 6. RESULT REVIEW HISTORY
CREATE TABLE IF NOT EXISTS public.result_reviews (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    submission_id uuid NOT NULL
      REFERENCES public.result_submissions(id),
    reviewer_id uuid NOT NULL REFERENCES public.profiles(id),
    decision text NOT NULL CHECK (decision IN (
        'approved', 'rejected', 'correction_requested'
    )),
    comments text,
    reviewed_at timestamptz NOT NULL DEFAULT now()
);


-- 7. PUBLISHED RESULTS
CREATE TABLE IF NOT EXISTS public.published_results (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    student_id uuid NOT NULL REFERENCES public.students(id),
    class_id uuid NOT NULL REFERENCES public.classes(id),
    subject_id uuid NOT NULL REFERENCES public.subjects(id),
    session_id uuid NOT NULL REFERENCES public.academic_sessions(id),
    term_id uuid NOT NULL REFERENCES public.academic_terms(id),
    total_score numeric(7,2) NOT NULL CHECK (total_score >= 0),
    maximum_score numeric(7,2) NOT NULL CHECK (maximum_score > 0),
    position integer CHECK (position IS NULL OR position > 0),
    published_by uuid NOT NULL REFERENCES public.profiles(id),
    published_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (student_id, subject_id, term_id),
    CHECK (total_score <= maximum_score)
);


-- 8. PAYMENT CATEGORIES
CREATE TABLE IF NOT EXISTS public.payment_categories (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    category_code text NOT NULL UNIQUE
      CHECK (category_code IN (
        'pta', 'mssn', 'report_sheet', 'bece'
      )),
    category_name text NOT NULL,
    description text,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO public.payment_categories
    (category_code, category_name, description)
VALUES
    ('pta', 'PTA', 'Parent Teacher Association payment'),
    ('mssn', 'MSSN', 'MSSN payment'),
    ('report_sheet', 'Report Sheet', 'Report sheet payment'),
    ('bece', 'BECE', 'Basic Education Certificate Examination payment')
ON CONFLICT (category_code) DO NOTHING;


-- 9. STUDENT PAYMENT OBLIGATIONS
-- Each category has its own independent payment record.
CREATE TABLE IF NOT EXISTS public.student_payments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    student_id uuid NOT NULL REFERENCES public.students(id),
    category_id uuid NOT NULL
      REFERENCES public.payment_categories(id),
    session_id uuid NOT NULL REFERENCES public.academic_sessions(id),
    amount numeric(12,2) NOT NULL DEFAULT 0 CHECK (amount >= 0),
    payment_status text NOT NULL DEFAULT 'unpaid'
      CHECK (payment_status IN ('paid', 'unpaid')),
    paid_at timestamptz,
    marked_by uuid REFERENCES public.profiles(id),
    notes text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (student_id, category_id, session_id),
    CHECK (
      (payment_status = 'unpaid' AND paid_at IS NULL)
      OR
      (payment_status = 'paid' AND paid_at IS NOT NULL)
    )
);


-- BECE eligibility: new BECE obligations only for JSS3.
CREATE OR REPLACE FUNCTION public.validate_bece_eligibility()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    selected_category text;
    is_jss3 boolean;
BEGIN
    SELECT category_code
    INTO selected_category
    FROM public.payment_categories
    WHERE id = NEW.category_id;

    IF selected_category = 'bece' THEN
        SELECT EXISTS (
            SELECT 1
            FROM public.student_enrollments e
            JOIN public.classes c ON c.id = e.class_id
            WHERE e.student_id = NEW.student_id
              AND e.session_id = NEW.session_id
              AND e.enrollment_status = 'active'
              AND c.class_level = 3
        )
        INTO is_jss3;

        IF NOT is_jss3 THEN
            RAISE EXCEPTION
              'BECE payment is restricted to currently enrolled JSS3 students.';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_bece_eligibility
ON public.student_payments;

CREATE TRIGGER trg_validate_bece_eligibility
BEFORE INSERT OR UPDATE OF student_id, category_id, session_id
ON public.student_payments
FOR EACH ROW EXECUTE FUNCTION public.validate_bece_eligibility();


-- 10. PAYMENT HISTORY
CREATE TABLE IF NOT EXISTS public.payment_history (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    payment_id uuid NOT NULL REFERENCES public.student_payments(id),
    old_status text,
    new_status text NOT NULL,
    amount numeric(12,2) NOT NULL,
    changed_by uuid REFERENCES public.profiles(id),
    change_note text,
    changed_at timestamptz NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION public.record_payment_history()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO public.payment_history
            (payment_id, old_status, new_status, amount, changed_by)
        VALUES
            (NEW.id, NULL, NEW.payment_status, NEW.amount, NEW.marked_by);

    ELSIF OLD.payment_status IS DISTINCT FROM NEW.payment_status
       OR OLD.amount IS DISTINCT FROM NEW.amount THEN

        INSERT INTO public.payment_history
            (payment_id, old_status, new_status, amount, changed_by)
        VALUES
            (NEW.id, OLD.payment_status, NEW.payment_status,
             NEW.amount, NEW.marked_by);
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_record_payment_history
ON public.student_payments;

CREATE TRIGGER trg_record_payment_history
AFTER INSERT OR UPDATE ON public.student_payments
FOR EACH ROW EXECUTE FUNCTION public.record_payment_history();


-- 11. TIMETABLE
CREATE TABLE IF NOT EXISTS public.timetable_entries (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    class_id uuid NOT NULL REFERENCES public.classes(id),
    subject_id uuid REFERENCES public.subjects(id),
    teacher_id uuid REFERENCES public.profiles(id),
    session_id uuid NOT NULL REFERENCES public.academic_sessions(id),
    day_of_week smallint NOT NULL CHECK (day_of_week BETWEEN 1 AND 7),
    period_number integer NOT NULL CHECK (period_number > 0),
    start_time time NOT NULL,
    end_time time NOT NULL,
    entry_type text NOT NULL DEFAULT 'lesson'
      CHECK (entry_type IN ('lesson', 'break', 'assembly', 'other')),
    title text,
    room text,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (end_time > start_time),
    CHECK (
      (entry_type = 'lesson' AND subject_id IS NOT NULL
       AND teacher_id IS NOT NULL)
      OR entry_type <> 'lesson'
    )
);

CREATE INDEX IF NOT EXISTS idx_timetable_class_day
ON public.timetable_entries(class_id, day_of_week, period_number);

CREATE INDEX IF NOT EXISTS idx_timetable_teacher_day
ON public.timetable_entries(teacher_id, day_of_week, period_number);


-- 12. EVENTS
CREATE TABLE IF NOT EXISTS public.school_events (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    title text NOT NULL,
    description text,
    venue text,
    start_at timestamptz NOT NULL,
    end_at timestamptz,
    audience text NOT NULL DEFAULT 'everyone'
      CHECK (audience IN (
        'everyone', 'teachers', 'students', 'specific_class'
      )),
    target_class_id uuid REFERENCES public.classes(id),
    created_by uuid NOT NULL REFERENCES public.profiles(id),
    is_published boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (end_at IS NULL OR end_at >= start_at),
    CHECK (
      (audience = 'specific_class' AND target_class_id IS NOT NULL)
      OR audience <> 'specific_class'
    )
);


-- 13. ANNOUNCEMENTS
CREATE TABLE IF NOT EXISTS public.announcements (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    title text NOT NULL,
    message text NOT NULL,
    audience text NOT NULL DEFAULT 'everyone'
      CHECK (audience IN (
        'everyone', 'teachers', 'students', 'specific_class'
      )),
    target_class_id uuid REFERENCES public.classes(id),
    created_by uuid NOT NULL REFERENCES public.profiles(id),
    published_at timestamptz,
    expires_at timestamptz,
    is_published boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (
      (audience = 'specific_class' AND target_class_id IS NOT NULL)
      OR audience <> 'specific_class'
    )
);


-- 14. NOTIFICATIONS
CREATE TABLE IF NOT EXISTS public.notifications (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    recipient_id uuid NOT NULL REFERENCES public.profiles(id)
      ON DELETE CASCADE,
    title text NOT NULL,
    message text NOT NULL,
    notification_type text NOT NULL,
    related_entity_type text,
    related_entity_id uuid,
    is_read boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_notifications_recipient
ON public.notifications(recipient_id, is_read, created_at DESC);


-- 15. ENABLE ROW LEVEL SECURITY
ALTER TABLE public.attendance ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assessment_components ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assessments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_scores ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.result_submissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.result_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.published_results ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.timetable_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.school_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.announcements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;


-- ==========================================================
-- STAGE 2 COMPLETE
-- ==========================================================

SELECT 'Stage 2 academic operations created successfully' AS result;
  
