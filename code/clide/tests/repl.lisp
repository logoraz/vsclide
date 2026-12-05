(defpackage :clide/tests/repl
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:interface-suite)
  (:import-from :clide/base/jsonrpc
                #:make-object)
  (:import-from :clide/tests/harness/slynk
                #:slynk-port
                #:session
                #:rpc
                #:result
                #:error-code
                #:await-note
                #:forget-notes
                #:with-ide
                #:connect-ide
                #:eval-ide
                #:create-repl
                #:repl-send
                #:debug-params)
  (:documentation "The REPL methods."))

(in-package :clide/tests/repl)


;;; Code:

(in-suite interface-suite)

(defun await-prompt (session)
  "Wait for the next prompt notification."
  (await-note session "ide/repl/prompt"))

(defun value-text-p (text note)
  "Return true when the first value in the ide/repl/values NOTE starts
with TEXT.  Slynk adds bit counts and radixes after integers."
  (eql 0 (search text (first-value-text note))))

(defun first-value-text (note)
  "Return the text of the first value in the ide/repl/values NOTE."
  (gethash "text" (aref (gethash "values"
                                 (gethash "params" note))
                        0)))

(test repl-evaluates
  "A REPL returns values and then prompts again."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((id (create-repl session)))
      (repl-send session id "(+ 40 2)")
      (let ((note (await-note session "ide/repl/values")))
        (is (= id (gethash "replId" (gethash "params" note))))
        (is (value-text-p "42" note)))
      (await-prompt session)
      (repl-send session id "(* 6 7)")
      (is (value-text-p "42" (await-note session "ide/repl/values"))))))

(test repl-keeps-history
  "The prompt counts the entries evaluated so far."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((id (create-repl session)))
      (repl-send session id "1")
      (let ((note (await-prompt session)))
        (is (= 1 (gethash "entry" (gethash "params" note))))
        (is (= 0 (gethash "level" (gethash "params" note))))))))

(test repl-value-can-be-inspected
  "A REPL value names its place, and can be inspected from there."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((id (create-repl session)))
      (repl-send session id "(list 1 2)")
      (let* ((note (await-note session "ide/repl/values"))
             (value (aref (gethash "values" (gethash "params" note)) 0))
             (content (result
                       (rpc session "ide/inspect/replValue"
                            (make-object "replId" id
                                         "entry" (gethash "index" value)
                                         "value" (gethash "value" value))))))
        (is (= 0 (gethash "value" value)))
        (is (search "CONS" (gethash "title" content)))
        (is (plusp (length (gethash "parts" content))))))))

(test repl-output
  "Output printed by the code arrives as a notification."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((id (create-repl session)))
      (repl-send session id "(format t \"hello~%\")")
      (is (await-note session "ide/repl/output"
                      (lambda (params)
                        (search "hello" (gethash "text" params))))))))

(defun quit-debugger (session open)
  "Quit the debugger described by the ide/debug/open params OPEN."
  (result (rpc session "ide/debug/quit" (debug-params open))))

(test repl-survives-errors
  "An error opens the debugger; quitting aborts the evaluation and the
REPL still works."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((id (create-repl session)))
      (repl-send session id "(error \"boom\")")
      (let ((open (gethash "params" (await-note session "ide/debug/open"))))
        (is (search "boom" (gethash "message" (gethash "condition" open))))
        (quit-debugger session open))
      (await-note session "ide/repl/aborted")
      (await-prompt session)
      (repl-send session id "(+ 1 1)")
      (is (value-text-p "2" (await-note session "ide/repl/values"))))))

(test repl-interrupt
  "A running evaluation can be interrupted, which opens the debugger."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((id (create-repl session)))
      (repl-send session id "(loop (sleep 0.01))")
      (sleep 0.5)
      (result (rpc session "ide/repl/interrupt"
                   (make-object "replId" id)))
      (quit-debugger session
                     (gethash "params"
                              (await-note session "ide/debug/open")))
      (await-note session "ide/repl/aborted")
      (await-prompt session)
      (repl-send session id "(+ 1 1)")
      (is (value-text-p "2" (await-note session "ide/repl/values"))))))

(test repl-close
  "A closed REPL is gone."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((id (create-repl session)))
      (is (eq 'null (result (rpc session "ide/repl/close"
                                 (make-object "replId" id)))))
      (is (= -32602 (error-code
                     (rpc session "ide/repl/send"
                          (make-object "replId" id "text" "1"))))))))

(test repl-sync-package
  "ide/repl/syncPackage changes the package of the REPL and its prompt."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (eval-ide session "(defpackage :locutus-sync (:use :cl))")
    (let ((id (create-repl session)))
      (forget-notes session "ide/repl/prompt")
      (let ((reply (result (rpc session "ide/repl/syncPackage"
                                (make-object "replId" id
                                             "package" "LOCUTUS-SYNC")))))
        (is (string= "LOCUTUS-SYNC" (gethash "package" reply))))
      (let ((note (await-prompt session)))
        (is (string= "LOCUTUS-SYNC"
                     (gethash "package" (gethash "params" note)))))
      (repl-send session id "(package-name *package*)")
      (is (value-text-p "\"LOCUTUS-SYNC\"" (await-note session
                                                       "ide/repl/values"))))))

(test repl-sync-unknown-package
  "A package that does not exist is a failure, and the REPL stays usable."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((id (create-repl session)))
      (is (= -32003 (error-code
                     (rpc session "ide/repl/syncPackage"
                          (make-object "replId" id
                                       "package" "LOCUTUS-NOWHERE")))))
      (repl-send session id "(+ 1 1)")
      (is (value-text-p "2" (await-note session "ide/repl/values"))))))

(test repl-sync-unknown-repl
  "Syncing a REPL that does not exist is an invalid-params error."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (is (= -32602 (error-code
                   (rpc session "ide/repl/syncPackage"
                        (make-object "replId" 999 "package" "CL-USER")))))))

(test repl-two-at-once
  "Two REPLs keep separate histories."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((one (create-repl session))
          (two (create-repl session)))
      (is (/= one two))
      (repl-send session one "(defvar *clide-test* 5)")
      (await-note session "ide/repl/values")
      (await-prompt session)
      (repl-send session two "(+ 1 1)")
      (let ((note (await-note session "ide/repl/values")))
        (is (= two (gethash "replId" (gethash "params" note))))))))
