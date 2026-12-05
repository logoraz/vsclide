(defpackage :clide/extension/hook-runner
  (:use :cl)
  (:import-from :bordeaux-threads-2
                #:make-thread)
  (:import-from :clide/extension/user
                #:user-package-name
                #:describe-condition)
  (:import-from :clide/extension/hooks
                #:hook-name
                #:hook-function
                #:hooks-for)
  (:export #:fire-hook)
  (:documentation "Runs the hooks of the user's config when an event
happens."))

(in-package :clide/extension/hook-runner)


;;; Code:

(defun run-hooks (hooks event)
  "Call each of HOOKS with EVENT, in order.  What a hook prints goes to
standard error, and one that fails is said so there; the others still
run."
  (let ((*standard-output* *error-output*)
        (*package* (find-package (user-package-name))))
    (dolist (hook hooks)
      (handler-case
          (handler-bind ((warning #'muffle-warning))
            (funcall (hook-function hook) event))
        (error (condition)
          (format *error-output* "clide: hook ~a failed: ~a~%"
                  (hook-name hook) (describe-condition condition))
          (finish-output *error-output*))))))

(defun fire-hook (event)
  "Run the hooks that want EVENT, in order, in a thread of their own, so
that what happened never waits for them.  Return the thread, or NIL when
no hook wants EVENT."
  (let ((hooks (hooks-for event)))
    (when hooks
      (make-thread (lambda () (run-hooks hooks event))
                   :name "clide-hooks"))))
