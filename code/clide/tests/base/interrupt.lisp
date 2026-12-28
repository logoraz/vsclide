(defpackage :clide/tests/base/interrupt
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:base-suite)
  (:import-from :clide/base/jsonrpc
                #:make-object)
  (:import-from :clide/tests/harness/slynk
                #:slynk-port
                #:session
                #:rpc
                #:send-request
                #:await-note
                #:await-reply
                #:error-code
                #:debug-params
                #:with-ide
                #:connect-ide)
  (:documentation "The interrupt method."))

(in-package :clide/tests/base/interrupt)


;;; Code:

(in-suite base-suite)

(test interrupt-opens-the-debugger-of-a-running-evaluation
  "An evaluation that runs on is interrupted into the debugger, which
can then be left."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((id (send-request session "ide/eval"
                            (make-object "code" "(sleep 60)"))))
      (sleep 1)
      (rpc session "ide/interrupt")
      (let ((open (gethash "params"
                           (await-note session "ide/debug/open"))))
        (is (not (null (gethash "threadId" open))))
        (rpc session "ide/debug/quit" (debug-params open))
        (await-note session "ide/debug/return")
        (await-reply session id)))))

(test interrupt-needs-a-connection
  "Without a connection the request is an error."
  (with-ide (session slynk-port)
    (declare (ignorable slynk-port))
    (is (= -32002 (error-code (rpc session "ide/interrupt"))))))
