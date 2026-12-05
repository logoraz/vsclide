(defpackage :clide/tests/ide-hooks
  (:use :cl :5am)
  (:import-from :bordeaux-threads-2
                #:make-semaphore
                #:signal-semaphore
                #:wait-on-semaphore)
  (:import-from :clide/tests/suite
                #:interface-suite)
  (:import-from :clide/extension/hooks
                #:hook
                #:register-hook
                #:connect-event
                #:disconnect-event
                #:eval-event
                #:event-ide
                #:event-reason
                #:event-code
                #:event-ok
                #:event-value
                #:event-output)
  (:import-from :clide/base/jsonrpc
                #:make-object)
  (:import-from :clide/base/hub
                #:ide-id)
  (:import-from :clide/tests/harness/slynk
                #:slynk-port
                #:session
                #:rpc
                #:result
                #:with-ide
                #:connect-ide
                #:eval-ide
                #:create-repl
                #:repl-send)
  (:documentation "Hooks fired by the ide methods."))

(in-package :clide/tests/ide-hooks)


;;; Code:

(in-suite interface-suite)

;;; Hooks

(defun listen-for (name type)
  "Register a hook called NAME on the events of TYPE, and return a
semaphore it signals and a function that returns the events heard."
  (let ((semaphore (make-semaphore))
        (events '()))
    (register-hook (make-instance 'hook
                                  :name name :event-type type
                                  :function (lambda (event)
                                              (push event events)
                                              (signal-semaphore semaphore))))
    (values semaphore (lambda () (reverse events)))))

(test hooks-hear-connect-eval-and-disconnect
  "A connection, an evaluation and a disconnection each fire their
hooks, with what happened."
  (multiple-value-bind (connected connects)
      (listen-for "locutus-hears-connect" 'connect-event)
    (multiple-value-bind (evaluated evals)
        (listen-for "locutus-hears-eval" 'eval-event)
      (multiple-value-bind (disconnected disconnects)
          (listen-for "locutus-hears-disconnect" 'disconnect-event)
        (with-ide (session slynk-port)
          (let ((id (gethash "connectionId"
                             (connect-ide session slynk-port))))
            (is (wait-on-semaphore connected :timeout 10))
            (is (eql id (ide-id (event-ide (first (funcall connects))))))
            (eval-ide session "(+ 1 1)")
            (is (wait-on-semaphore evaluated :timeout 10))
            (let ((event (first (funcall evals))))
              (is (equal "(+ 1 1)" (event-code event)))
              (is (event-ok event))
              (is (equal "2" (event-value event))))
            (rpc session "ide/disconnect"
                 (make-object "connectionId" id))
            (is (wait-on-semaphore disconnected :timeout 10))
            (is (equal "disconnected"
                       (event-reason (first (funcall disconnects)))))))))))

(test hooks-hear-a-debug-evaluation
  "An evaluation with the debug parameter, as the editor sends it, fires
the eval hooks too."
  (multiple-value-bind (evaluated evals)
      (listen-for "locutus-hears-debug-eval" 'eval-event)
    (with-ide (session slynk-port)
      (connect-ide session slynk-port)
      (let ((params (make-object "code" "(+ 2 3)")))
        (setf (gethash "debug" params) t)
        (is (equal "5" (gethash "value"
                                (result (rpc session "ide/eval" params))))))
      (is (wait-on-semaphore evaluated :timeout 10))
      (let ((event (first (funcall evals))))
        (is (equal "(+ 2 3)" (event-code event)))
        (is (event-ok event))
        (is (equal "5" (event-value event)))))))

(test hooks-hear-a-repl-evaluation
  "An evaluation in the REPL fires the eval hooks with the input, the
output and the printed value."
  (multiple-value-bind (evaluated evals)
      (listen-for "locutus-hears-repl-eval" 'eval-event)
    (with-ide (session slynk-port)
      (connect-ide session slynk-port)
      (let ((id (create-repl session)))
        (repl-send session id "(progn (princ \"hi\") (+ 3 4))")
        (is (wait-on-semaphore evaluated :timeout 10))
        (let ((event (first (funcall evals))))
          (is (equal "(progn (princ \"hi\") (+ 3 4))" (event-code event)))
          (is (event-ok event))
          (is (equal "7" (event-value event)))
          (is (equal "hi" (event-output event))))))))
