(defpackage :clide/tests/base/debugger
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:base-suite)
  (:import-from :clide/base/jsonrpc
                #:make-object)
  (:import-from :clide/tests/harness/slynk
                #:slynk-port
                #:session
                #:rpc
                #:await-reply
                #:result
                #:error-code
                #:await-note
                #:with-ide
                #:connect-ide
                #:start-debugging
                #:debug-params
                #:finish-debugging)
  (:documentation "The debugger methods."))

(in-package :clide/tests/base/debugger)


;;; Code:

(in-suite base-suite)

(defun restart-index (open name)
  "Return the index of the first restart called NAME in OPEN, or NIL."
  (position name (gethash "restarts" open)
            :key (lambda (restart) (gethash "name" restart))
            :test #'string=))

(test debug-evaluation-without-error
  "With the debugger on, a good evaluation is still a plain value."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((value (result (rpc session "ide/eval"
                              (make-object "code" "(+ 1 2)" "debug" t)))))
      (is (eq t (gethash "ok" value)))
      (is (eql 0 (search "3" (gethash "value" value)))))))

(test debug-opens-on-error
  "An error opens the debugger with its condition, restarts and frames."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (multiple-value-bind (id open)
        (start-debugging session "(error \"locutus boom\")")
      (is (integerp (gethash "threadId" open)))
      (is (= 1 (gethash "level" open)))
      (is (search "locutus boom"
                  (gethash "message" (gethash "condition" open))))
      (is (search "SIMPLE-ERROR"
                  (gethash "type" (gethash "condition" open))))
      (is (restart-index open "ABORT"))
      (is (plusp (length (gethash "frames" open))))
      (let ((frame (aref (gethash "frames" open) 0)))
        (is (= 0 (gethash "index" frame)))
        (is (stringp (gethash "text" frame))))
      (let ((reply (finish-debugging session id open)))
        (is (eq nil (gethash "ok" (result reply))))))))

(test debug-quit-returns-the-evaluation
  "Quitting ends the evaluation with ok false."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (multiple-value-bind (id open)
        (start-debugging session "(error \"locutus quit\")")
      (let ((value (result (finish-debugging session id open))))
        (is (eq nil (gethash "ok" value)))
        (is (stringp (gethash "error" value)))))))

(test debug-restart-by-index
  "Invoking a restart leaves the debugger."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (multiple-value-bind (id open)
        (start-debugging session "(error \"locutus restart\")")
      (result (rpc session "ide/debug/restart"
                   (debug-params open
                                 "level" (gethash "level" open)
                                 "index" (restart-index open "ABORT"))))
      (let ((note (await-note session "ide/debug/return")))
        (is (= (gethash "level" open)
               (gethash "level" (gethash "params" note)))))
      (is (eq nil (gethash "ok" (result (await-reply session id))))))))

(test debug-continue
  "The continue restart resumes the evaluation."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (multiple-value-bind (id open)
        (start-debugging session "(progn (cerror \"Go on\" \"locutus\") 42)")
      (is (restart-index open "CONTINUE"))
      (result (rpc session "ide/debug/continue" (debug-params open)))
      (let ((value (result (await-reply session id))))
        (is (eq t (gethash "ok" value)))
        (is (eql 0 (search "42" (gethash "value" value))))))))

(test debug-backtrace
  "More frames can be fetched, in ranges."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (multiple-value-bind (id open)
        (start-debugging session "(error \"locutus frames\")")
      (let ((frames (gethash "frames"
                             (result (rpc session "ide/debug/backtrace"
                                          (debug-params open
                                                        "start" 0
                                                        "end" 3))))))
        (is (= 3 (length frames)))
        (is (= 2 (gethash "index" (aref frames 2)))))
      (finish-debugging session id open))))

(test debug-frame-details
  "A frame reports locals, catch tags, its package and a location."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (multiple-value-bind (id open)
        (start-debugging session "(error \"locutus details\")")
      (let ((details (result (rpc session "ide/debug/frame"
                                  (debug-params open "frame" 0)))))
        (is (vectorp (gethash "locals" details)))
        (is (vectorp (gethash "catchTags" details)))
        (is (stringp (gethash "package" details)))
        (let ((location (gethash "location" details)))
          (is (or (eq 'null location) (hash-table-p location)))))
      (finish-debugging session id open))))

(test debug-eval-in-frame
  "Code runs in a frame, with plain and pretty-printed results."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (multiple-value-bind (id open)
        (start-debugging session "(error \"locutus eval\")")
      (let ((value (result (rpc session "ide/debug/eval"
                                (debug-params open "frame" 0
                                                   "code" "(+ 1 2)")))))
        (is (eq t (gethash "ok" value)))
        (is (eql 0 (search "3" (gethash "text" value)))))
      (let ((value (result (rpc session "ide/debug/eval"
                                (debug-params open "frame" 0
                                                   "code" "(list 1 2)"
                                                   "pprint" t)))))
        (is (eq t (gethash "ok" value)))
        (is (search "(1 2)" (gethash "text" value))))
      (finish-debugging session id open))))

(test debug-step-needs-a-kind
  "Stepping with an unknown kind is an invalid request."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (multiple-value-bind (id open)
        (start-debugging session "(error \"locutus step\")")
      (is (= -32602 (error-code
                     (rpc session "ide/debug/step"
                          (debug-params open "frame" 0 "kind" "sideways")))))
      (finish-debugging session id open))))

(test debug-break-on-signals
  "Break on signals toggles, and toggling back restores it."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((first (gethash "message"
                          (result (rpc session "ide/debug/breakOnSignals"))))
          (second (gethash "message"
                           (result (rpc session
                                        "ide/debug/breakOnSignals")))))
      (is (search "*break-on-signals*" first))
      (is (string/= first second)))))

(test debug-needs-a-connection
  "Debugger requests before connecting are not-connected errors."
  (with-ide (session slynk-port)
    (is (= -32002 (error-code
                   (rpc session "ide/debug/backtrace"
                        (make-object "threadId" 1 "start" 0)))))))
