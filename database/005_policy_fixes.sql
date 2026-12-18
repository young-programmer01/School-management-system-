-- ==========================================================
-- SCHOOL MANAGEMENT SYSTEM
-- MIGRATION: 005_policy_fixes.sql
-- Fixes gaps in the Stage 3 row-level security policies.
-- ==========================================================

-- Allow students to read their own student scores.
DROP POLICY IF EXISTS scores_read ON public.student_scores;

CREATE POLICY scores_read
ON public.student_scores
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR public.owns_student_record(student_id)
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

-- Allow administrators and class masters to delete attendance.
DROP POLICY IF EXISTS attendance_delete ON public.attendance;

CREATE POLICY attendance_delete
ON public.attendance
FOR DELETE TO authenticated
USING (
    public.is_admin()
    OR public.is_class_master_for(class_id, session_id)
);

-- Restrict class-master announcement access to active-session assignments.
DROP POLICY IF EXISTS announcements_read ON public.announcements;

CREATE POLICY announcements_read
ON public.announcements
FOR SELECT TO authenticated
USING (
    public.is_admin()
    OR (
        is_published = true
        AND (expires_at IS NULL OR expires_at > now())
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
                        JOIN public.academic_sessions acs
                          ON acs.id = cma.session_id
                        WHERE cma.class_id = announcements.target_class_id
                          AND cma.teacher_id = (SELECT auth.uid())
                          AND acs.is_active = true
                    )
                )
            )
        )
    )
);

SELECT 'Stage 3 policy fixes installed' AS result;
