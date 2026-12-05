(defpackage :clide/tests/extension/hook-runner
  (:use :cl :5am)
  (:import-from :bordeaux-threads-2
                #:join-thread)
  (:import-from :clide/tests/suite
                #:extension-suite)
  (:import-from :usocket
                #:socket-close)
  (:import-from :clide/base/jsonrpc
                #:make-object)
  (:import-from :clide/base/server
                #:make-server
                #:start-server
                #:stop-server)
  (:import-from :clide/extension/hooks
                #:event)
  (:import-from :clide/extension/hook-runner
                #:fire-hook)
  (:import-from :clide/ide
                #:register-ide-methods)
  (:import-from :clide/events
                #:register-event-methods)
  (:import-from :clide/tests/harness/server
                #:token
                #:connect
                #:call
                #:initialize
                #:define-in-user)
  (:documentation "Firing hooks."))

(in-package :clide/tests/extension/hook-runner)


;;; Code:

(in-suite extension-suite)

;;; Hooks

(defclass locutus-event (event) ()
  (:documentation "An event only the tests of the hooks fire."))

(defclass locutus-quiet-event () ()
  (:documentation "An event no hook wants, not even one on EVENT."))

(defvar *fired* '()
  "What the hooks of the tests have done, last first.")

(test fire-hook-runs-the-hooks-and-isolates-failures
  "The hooks run in order in a thread of their own, and one that fails
does not stop the next."
  (setf *fired* '())
  (define-in-user "(define-hook locutus-one
                       clide/tests/extension/hook-runner::locutus-event ()
                     (push :one clide/tests/extension/hook-runner::*fired*))")
  (define-in-user "(define-hook locutus-two
                       clide/tests/extension/hook-runner::locutus-event ()
                     (error \"boom\"))")
  (define-in-user "(define-hook locutus-three
                       clide/tests/extension/hook-runner::locutus-event ()
                     (push :three clide/tests/extension/hook-runner::*fired*))")
  (let ((*error-output* (make-broadcast-stream)))
    (join-thread (fire-hook (make-instance 'locutus-event))))
  (is (equal '(:three :one) *fired*))
  (is (null (fire-hook (make-instance 'locutus-quiet-event)))))

(test saved-event-method-fires-save-hooks
  "events/saved fires the save hooks with the path."
  (define-in-user "(define-hook locutus-saved save-event (event)
                     (push (event-path event)
                           clide/tests/extension/hook-runner::*fired*))")
  (setf *fired* '())
  (let* ((server (make-server :token (token)))
         (hub (register-ide-methods server)))
    (register-event-methods hub)
    (let ((port (start-server server)))
      (unwind-protect
           (multiple-value-bind (socket stream) (connect port)
             (unwind-protect
                  (progn
                    (initialize stream (token))
                    (call stream 2 "events/saved"
                          (make-object "path" "/home/locutus/a.lisp"))
                    (loop :repeat 100
                          :until *fired*
                          :do (sleep 0.05)))
               (socket-close socket)))
        (stop-server server))))
  (is (equal '("/home/locutus/a.lisp") *fired*)))
