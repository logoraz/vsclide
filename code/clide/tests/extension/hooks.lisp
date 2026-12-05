(defpackage :clide/tests/extension/hooks
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:extension-suite)
  (:import-from :clide/extension/hooks
                #:connect-event
                #:save-event
                #:hook-description
                #:hook-function
                #:hook-name
                #:find-hook
                #:hooks-for)
  (:import-from :clide/tests/harness/unit
                #:eval-in-user)
  (:documentation "Hooks defined by the user config."))

(in-package :clide/tests/extension/hooks)


;;; Code:

(in-suite extension-suite)

;;; Hooks

(defun hook-names (hooks names)
  "Return the names of HOOKS that are among NAMES, in the order of HOOKS."
  (remove-if-not (lambda (name) (member name names :test #'string=))
                 (mapcar #'hook-name hooks)))

(test define-hook-registers-a-hook
  "A hook is found by its lower case name, its description is the string
before the body, and its function takes the event."
  (eval-in-user "(define-hook locutus-on-save save-event (event)
                   \"Note saves.\"
                   (event-path event))")
  (let ((hook (find-hook "locutus-on-save")))
    (is (equal "Note saves." (hook-description hook)))
    (is (equal "/x.lisp"
               (funcall (hook-function hook)
                        (make-instance 'save-event :path "/x.lisp"))))
    (is (null (find-hook "locutus-missing")))))

(defun forget-hook (name)
  "Remove the hook NAME from the table of hooks."
  (setf clide/extension/hooks::*hooks*
        (remove name clide/extension/hooks::*hooks*
                :key #'hook-name :test #'string=)))

(test hooks-want-their-events-and-the-subclasses
  "A hook sees the events of its class and of its subclasses only, and
one on a class that is not known is passed over.  The unknown class is
named by one hook only for this test, with the warnings it brings thrown
away, and its summary made here."
  (eval-in-user "(define-hook locutus-any event () 1)")
  (eval-in-user "(define-hook locutus-connect connect-event () 2)")
  (eval-in-user "(define-hook locutus-unknown no-such-class-here () 3)")
  (let ((names '("locutus-any" "locutus-connect" "locutus-unknown"))
        (*error-output* (make-broadcast-stream)))
    (unwind-protect
         (with-compilation-unit (:override t)
           (is (equal '("locutus-any" "locutus-connect")
                      (hook-names (hooks-for (make-instance 'connect-event))
                                  names)))
           (is (equal '("locutus-any")
                      (hook-names (hooks-for (make-instance 'save-event
                                                            :path "/x"))
                                  names))))
      (forget-hook "locutus-unknown"))))

(test defining-a-hook-again-replaces-it-in-place
  "A name defined again keeps its place in the order."
  (eval-in-user "(define-hook locutus-first event () 1)")
  (eval-in-user "(define-hook locutus-second event () 2)")
  (eval-in-user "(define-hook locutus-first event () 3)")
  (let ((event (make-instance 'connect-event)))
    (is (equal '("locutus-first" "locutus-second")
               (hook-names (hooks-for event)
                           '("locutus-first" "locutus-second"))))
    (is (eql 3 (funcall (hook-function (find-hook "locutus-first"))
                        event)))))
