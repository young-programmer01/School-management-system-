

-- ==========================================================
-- SCHOOL MANAGEMENT SYSTEM
-- STAGE 3: SECURITY AND ROLE-BASED ACCESS CONTROL
-- Migration: 004_security_policies.sql
-- ==========================================================

-- 1. SECURITY HELPER FUNCTIONS
-- SECURITY DEFINER avoids recursive RLS checks.
-- These functions must only return permissions for auth.uid().

CREATE OR REPLACE FUNCTION public.is_active_user()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.profiles p
        WHERE p.id = (SELECT auth.uid())
          AND p.account_status = 'active'
    );
$$;

CREATE OR REPLACE FUNCTION public.has_role(required_role text)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.user_role_assignments ura
        JOIN public.role_catalog rc ON rc.id = ura.role_id
        JOIN public.profiles p ON p.id = ura.user_id
        WHERE ura.user_id = (SELECT auth.uid())
          AND rc.role_code = required_role
          AND p.account_status = 'active'
    );
$$;

CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT public.has_role('admin');
$$;

CREATE OR REPLACE FUNCTION public.is_teacher_for(
    target_class uuid,
    target_subject uuid,
    target_session uuid
)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.teacher_assignments ta
        WHERE ta.teacher_id = (SELECT auth.uid())
          AND ta.class_id = target_class
          AND ta.subject_id = target_subject
          AND ta.session_id = target_session
    )
    AND public.has_role('teacher');
$$;

CREATE OR REPLACE FUNCTION public.is_class_master_for(
    target_class uuid,
    target_session uuid
)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.class_master_assignments cma
        WHERE cma.teacher_id = (SELECT auth.uid())
          AND cma.class_id = target_class
          AND cma.session_id = target_session
    )
    AND public.has_role('class_master');
$$;

CREATE OR REPLACE FUNCTION public.is_exam_officer()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT public.has_role('exam_officer');
$$;

CREATE OR REPLACE FUNCTION public.owns_student_record(
    target_student uuid
)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.students s
        WHERE s.id = target_student
          AND s.linked_user_id = (SELECT auth.uid())
    )
    AND public.has_role('student');
$$;

-- 2. REMOVE OLD POLICIES BEFORE INSTALLING THIS SET

DO $$
DECLARE
    p record;
BEGIN
    FOR p IN
        SELECT schemaname, tablename, policyname
        FROM pg_policies
        WHERE schemaname = 'public'
    LOOP
        EXECUTE format(
            'DROP POLICY IF EXISTS %I ON %I.%I',
            p.policyname, p.schemaname, p.tablename
        );
    END LOOP;
END;
$$;


-- 3. SCHOOL SETTINGS
CREATE POLICY school_settings_read
ON public.school_settings
FOR SELECT TO authenticated
USING (public.is_active_user());

CREATE POLICY school_settings_admin
ON public.school_settings
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 4. PROFILES
CREATE POLICY profiles_read
ON public.profiles
FOR SELECT TO authenticated
USING (
    id = (SELECT auth.uid())
    OR public.is_admin()
);

CREATE POLICY profiles_admin_manage
ON public.profiles
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 5. ROLE CATALOG
CREATE POLICY roles_read
ON public.role_catalog
FOR SELECT TO authenticated
USING (public.is_active_user());

CREATE POLICY roles_admin_manage
ON public.role_catalog
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 6. USER ROLE ASSIGNMENTS
CREATE POLICY user_roles_read
ON public.user_role_assignments
FOR SELECT TO authenticated
USING (
    user_id = (SELECT auth.uid())
    OR public.is_admin()
);

CREATE POLICY user_roles_admin_manage
ON public.user_role_assignments
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 7. ACADEMIC SESSIONS
CREATE POLICY sessions_read
ON public.academic_sessions
FOR SELECT TO authenticated
USING (public.is_active_user());

CREATE POLICY sessions_admin_manage
ON public.academic_sessions
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 8. ACADEMIC TERMS
CREATE POLICY terms_read
ON public.academic_terms
FOR SELECT TO authenticated
USING (public.is_active_user());

CREATE POLICY terms_admin_manage
ON public.academic_terms
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 9. CLASSES
CREATE POLICY classes_read
ON public.classes
FOR SELECT TO authenticated
USING (public.is_active_user());

CREATE POLICY classes_admin_manage
ON public.classes
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 10. SUBJECTS
CREATE POLICY subjects_read
ON public.subjects
FOR SELECT TO authenticated
USING (public.is_active_user());

CREATE POLICY subjects_admin_manage
ON public.subjects
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 11. CLASS SUBJECTS
CREATE POLICY class_subjects_read
ON public.class_subjects
FOR SELECT TO authenticated
USING (public.is_active_user());

CREATE POLICY class_subjects_admin_manage
ON public.class_subjects
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 12. STUDENTS
CREATE POLICY students_read
ON public.students
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR public.owns_student_record(id)
    OR EXISTS (
        SELECT 1
        FROM public.student_enrollments e
        WHERE e.student_id = students.id
          AND (
            public.is_class_master_for(e.class_id, e.session_id)
            OR EXISTS (
                SELECT 1
                FROM public.teacher_assignments ta
                WHERE ta.teacher_id = (SELECT auth.uid())
                  AND ta.class_id = e.class_id
                  AND ta.session_id = e.session_id
            )
          )
    )
);

CREATE POLICY students_admin_manage
ON public.students
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 13. STUDENT ENROLMENTS
CREATE POLICY enrollments_read
ON public.student_enrollments
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR public.owns_student_record(student_id)
    OR public.is_class_master_for(class_id, session_id)
    OR EXISTS (
        SELECT 1
        FROM public.teacher_assignments ta
        WHERE ta.teacher_id = (SELECT auth.uid())
          AND ta.class_id = student_enrollments.class_id
          AND ta.session_id = student_enrollments.session_id
    )
);

CREATE POLICY enrollments_admin_manage
ON public.student_enrollments
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 14. TEACHER ASSIGNMENTS
CREATE POLICY teacher_assignments_read
ON public.teacher_assignments
FOR SELECT TO authenticated
USING (
    teacher_id = (SELECT auth.uid())
    OR public.is_admin()
    OR public.is_class_master_for(class_id, session_id)
);

CREATE POLICY teacher_assignments_admin_manage
ON public.teacher_assignments
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 15. CLASS MASTER ASSIGNMENTS
CREATE POLICY class_master_assignments_read
ON public.class_master_assignments
FOR SELECT TO authenticated
USING (
    teacher_id = (SELECT auth.uid())
    OR public.is_admin()
);

CREATE POLICY class_master_assignments_admin_manage
ON public.class_master_assignments
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 16. ATTENDANCE
CREATE POLICY attendance_read
ON public.attendance
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR public.owns_student_record(student_id)
    OR public.is_class_master_for(class_id, session_id)
    OR EXISTS (
        SELECT 1
        FROM public.teacher_assignments ta
        WHERE ta.teacher_id = (SELECT auth.uid())
          AND ta.class_id = attendance.class_id
          AND ta.session_id = attendance.session_id
    )
);

CREATE POLICY attendance_insert
ON public.attendance
FOR INSERT TO authenticated
WITH CHECK (
    public.is_admin()
    OR public.is_class_master_for(class_id, session_id)
);

CREATE POLICY attendance_update
ON public.attendance
FOR UPDATE TO authenticated
USING (
    public.is_admin()
    OR public.is_class_master_for(class_id, session_id)
)
WITH CHECK (
    public.is_admin()
    OR public.is_class_master_for(class_id, session_id)
);


-- 17. ASSESSMENT COMPONENTS
CREATE POLICY assessment_components_read
ON public.assessment_components
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR public.is_class_master_for(class_id, session_id)
    OR public.is_teacher_for(class_id, subject_id, session_id)
);

CREATE POLICY assessment_components_admin_manage
ON public.assessment_components
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());

CREATE POLICY assessment_components_teacher_insert
ON public.assessment_components
FOR INSERT TO authenticated
WITH CHECK (
    public.is_teacher_for(class_id, subject_id, session_id)
);


-- 18. ASSESSMENTS
CREATE POLICY assessments_read
ON public.assessments
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR EXISTS (
        SELECT 1
        FROM public.assessment_components ac
        WHERE ac.id = assessments.component_id
          AND (
            public.is_class_master_for(ac.class_id, ac.session_id)
            OR public.is_teacher_for(
                ac.class_id, ac.subject_id, ac.session_id
            )
          )
    )
);

CREATE POLICY assessments_admin_manage
ON public.assessments
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());

CREATE POLICY assessments_teacher_insert
ON public.assessments
FOR INSERT TO authenticated
WITH CHECK (
    created_by = (SELECT auth.uid())
    AND EXISTS (
        SELECT 1
        FROM public.assessment_components ac
        WHERE ac.id = assessments.component_id
          AND public.is_teacher_for(
              ac.class_id, ac.subject_id, ac.session_id
          )
    )
);


-- 19. STUDENT SCORES
CREATE POLICY scores_read
ON public.student_scores
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR EXISTS (
        SELECT 1
        FROM public.assessments a
        JOIN public.assessment_components ac
          ON ac.id = a.component_id
        WHERE a.id = student_scores.assessment_id
          AND (
            public.is_class_master_for(ac.class_id, ac.session_id)
            OR public.is_teacher_for(
                ac.class_id, ac.subject_id, ac.session_id
            )
          )
    )
);

CREATE POLICY scores_admin_manage
ON public.student_scores
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());

CREATE POLICY scores_teacher_insert
ON public.student_scores
FOR INSERT TO authenticated
WITH CHECK (
    entered_by = (SELECT auth.uid())
    AND EXISTS (
        SELECT 1
        FROM public.assessments a
        JOIN public.assessment_components ac
          ON ac.id = a.component_id
        WHERE a.id = student_scores.assessment_id
          AND public.is_teacher_for(
              ac.class_id, ac.subject_id, ac.session_id
          )
    )
);

CREATE POLICY scores_teacher_update
ON public.student_scores
FOR UPDATE TO authenticated
USING (
    EXISTS (
        SELECT 1
        FROM public.assessments a
        JOIN public.assessment_components ac
          ON ac.id = a.component_id
        WHERE a.id = student_scores.assessment_id
          AND public.is_teacher_for(
              ac.class_id, ac.subject_id, ac.session_id
          )
    )
)
WITH CHECK (
    updated_by = (SELECT auth.uid())
    AND EXISTS (
        SELECT 1
        FROM public.assessments a
        JOIN public.assessment_components ac
          ON ac.id = a.component_id
        WHERE a.id = student_scores.assessment_id
          AND public.is_teacher_for(
              ac.class_id, ac.subject_id, ac.session_id
          )
    )
);


-- 20. RESULT SUBMISSIONS
CREATE POLICY submissions_read
ON public.result_submissions
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR teacher_id = (SELECT auth.uid())
    OR public.is_class_master_for(class_id, session_id)
);

CREATE POLICY submissions_teacher_insert
ON public.result_submissions
FOR INSERT TO authenticated
WITH CHECK (
    teacher_id = (SELECT auth.uid())
    AND public.is_teacher_for(class_id, subject_id, session_id)
);

-- Direct updates are intentionally withheld.
-- Controlled submission/review functions will be added later.


-- 21. RESULT REVIEWS
CREATE POLICY reviews_read
ON public.result_reviews
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR reviewer_id = (SELECT auth.uid())
    OR EXISTS (
        SELECT 1
        FROM public.result_submissions rs
        WHERE rs.id = result_reviews.submission_id
          AND rs.teacher_id = (SELECT auth.uid())
    )
    OR EXISTS (
        SELECT 1
        FROM public.result_submissions rs
        WHERE rs.id = result_reviews.submission_id
          AND public.is_class_master_for(rs.class_id, rs.session_id)
    )
);

CREATE POLICY reviews_insert
ON public.result_reviews
FOR INSERT TO authenticated
WITH CHECK (
    reviewer_id = (SELECT auth.uid())
    AND EXISTS (
        SELECT 1
        FROM public.result_submissions rs
        WHERE rs.id = result_reviews.submission_id
          AND rs.teacher_id <> (SELECT auth.uid())
          AND (
            public.is_admin()
            OR public.is_class_master_for(rs.class_id, rs.session_id)
          )
    )
);


-- 22. PUBLISHED RESULTS
CREATE POLICY published_results_read
ON public.published_results
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR public.owns_student_record(student_id)
    OR public.is_class_master_for(
        class_id, session_id
    )
    OR public.is_teacher_for(
        class_id, subject_id, session_id
    )
);

CREATE POLICY published_results_admin_insert
ON public.published_results
FOR INSERT TO authenticated
WITH CHECK (public.is_admin());

-- Updates and deletions intentionally withheld.


-- 23. PAYMENT CATEGORIES
CREATE POLICY payment_categories_read
ON public.payment_categories
FOR SELECT TO authenticated
USING (public.is_active_user());

CREATE POLICY payment_categories_admin_manage
ON public.payment_categories
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 24. STUDENT PAYMENTS
CREATE POLICY payments_read
ON public.student_payments
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR public.owns_student_record(student_id)
    OR public.is_class_master_for(
        (
            SELECT e.class_id
            FROM public.student_enrollments e
            WHERE e.student_id = student_payments.student_id
              AND e.session_id = student_payments.session_id
        ),
        session_id
    )
);

CREATE POLICY payments_admin_insert
ON public.student_payments
FOR INSERT TO authenticated
WITH CHECK (public.is_admin());

CREATE POLICY payments_admin_update
ON public.student_payments
FOR UPDATE TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());

CREATE POLICY payments_exam_officer_bece
ON public.student_payments
FOR ALL TO authenticated
USING (
    public.is_exam_officer()
    AND EXISTS (
        SELECT 1 FROM public.payment_categories pc
        WHERE pc.id = student_payments.category_id
          AND pc.category_code = 'bece'
    )
)
WITH CHECK (
    public.is_exam_officer()
    AND EXISTS (
        SELECT 1 FROM public.payment_categories pc
        WHERE pc.id = student_payments.category_id
          AND pc.category_code = 'bece'
    )
);


-- 25. PAYMENT HISTORY
-- History writes are performed by the trusted database trigger.
ALTER FUNCTION public.record_payment_history()
SECURITY DEFINER;

ALTER FUNCTION public.record_payment_history()
SET search_path = '';

CREATE POLICY payment_history_read
ON public.payment_history
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR EXISTS (
        SELECT 1
        FROM public.student_payments sp
        WHERE sp.id = payment_history.payment_id
          AND public.owns_student_record(sp.student_id)
    )
);


-- 26. TIMETABLE
CREATE POLICY timetable_read
ON public.timetable_entries
FOR SELECT TO authenticated
USING (
    public.is_active_user()
);

CREATE POLICY timetable_admin_manage
ON public.timetable_entries
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 27. EVENTS
CREATE POLICY events_read
ON public.school_events
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR (
        is_published = true
        AND (
            audience = 'everyone'
            OR (
                audience = 'teachers'
                AND public.has_role('teacher')
            )
            OR (
                audience = 'students'
                AND public.has_role('student')
            )
            OR (
                audience = 'specific_class'
                AND (
                    public.is_class_master_for(
                        target_class_id,
                        (
                            SELECT e.session_id
                            FROM public.academic_sessions e
                            WHERE e.is_active = true
                            LIMIT 1
                        )
                    )
                    OR EXISTS (
                        SELECT 1
                        FROM public.student_enrollments se
                        WHERE se.class_id = school_events.target_class_id
                          AND se.student_id IN (
                              SELECT s.id
                              FROM public.students s
                              WHERE s.linked_user_id = (SELECT auth.uid())
                          )
                          AND se.enrollment_status = 'active'
                    )
                )
            )
        )
    )
);

CREATE POLICY events_admin_manage
ON public.school_events
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 28. ANNOUNCEMENTS
CREATE POLICY announcements_read
ON public.announcements
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR (
        is_published = true
        AND (
            expires_at IS NULL OR expires_at > now()
        )
        AND (
            audience = 'everyone'
            OR (audience = 'teachers' AND public.has_role('teacher'))
            OR (audience = 'students' AND public.has_role('student'))
            OR (
                audience = 'specific_class'
                AND (
                    EXISTS (
                        SELECT 1
                        FROM public.student_enrollments se
                        JOIN public.students s ON s.id = se.student_id
                        WHERE se.class_id = announcements.target_class_id
                          AND s.linked_user_id = (SELECT auth.uid())
                          AND se.enrollment_status = 'active'
                    )
                    OR EXISTS (
                        SELECT 1
                        FROM public.class_master_assignments cma
                        WHERE cma.class_id = announcements.target_class_id
                          AND cma.teacher_id = (SELECT auth.uid())
                    )
                )
            )
        )
    )
);

CREATE POLICY announcements_admin_manage
ON public.announcements
FOR ALL TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());


-- 29. NOTIFICATIONS
CREATE POLICY notifications_read
ON public.notifications
FOR SELECT TO authenticated
USING (
    recipient_id = (SELECT auth.uid())
    OR public.is_admin()
);

-- Notification updates will use a controlled function later.


-- 30. FUNCTION EXECUTION PERMISSIONS
REVOKE ALL ON FUNCTION public.is_active_user() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.has_role(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_admin() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_teacher_for(uuid, uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_class_master_for(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_exam_officer() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.owns_student_record(uuid) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.is_active_user() TO authenticated;
GRANT EXECUTE ON FUNCTION public.has_role(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_teacher_for(uuid, uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_class_master_for(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_exam_officer() TO authenticated;
GRANT EXECUTE ON FUNCTION public.owns_student_record(uuid) TO authenticated;


-- ==========================================================
-- STAGE 3 SECURITY POLICIES INSTALLED
-- IMPORTANT: Run security tests before production use.
-- ==========================================================

SELECT 'Stage 3 security policies installed' AS result;
