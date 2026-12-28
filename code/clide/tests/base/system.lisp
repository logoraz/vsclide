(defpackage :clide/tests/base/system
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:base-suite)
  (:import-from :clide/base/jsonrpc
                #:make-object)
  (:import-from :clide/tests/harness/slynk
                #:slynk-port
                #:session
                #:rpc
                #:result
                #:error-code
                #:with-ide
                #:connect-ide
                #:eval-ide)
  (:documentation "The system loading method."))

(in-package :clide/tests/base/system)


;;; Code:

(in-suite base-suite)

(defun write-system (directory)
  "Write a system named locutus-sys into DIRECTORY, a string that ends
in a slash, and return the name of its definition file."
  (ensure-directories-exist directory)
  (with-open-file (out (concatenate 'string directory "locutus-sys.lisp")
                       :direction :output :if-exists :supersede)
    (write-line "(defparameter cl-user::*locutus-loaded* 42)" out))
  (let ((file (concatenate 'string directory "locutus-sys.asd")))
    (with-open-file (out file :direction :output :if-exists :supersede)
      (write-line "(asdf:defsystem :locutus-sys" out)
      (write-line "  :components ((:file \"locutus-sys\")))" out))
    file))

(test load-system-loads-a-system-from-its-file
  "A system is loaded after its definition file, and its code runs."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let* ((file (write-system "/tmp/locutus-system-test/"))
           (result (result (rpc session "ide/loadSystem"
                                (make-object "system" "locutus-sys"
                                             "file" file)))))
      (is (eq t (gethash "ok" result)))
      (is (null (gethash "aborted" result)))
      (is (eql 0 (search "42" (gethash "value"
                                       (eval-ide
                                        session
                                        "cl-user::*locutus-loaded*"))))))))

(test load-system-needs-a-system
  "A request with no system is an invalid params error."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (is (= -32602 (error-code
                   (rpc session "ide/loadSystem" (make-object)))))))

(test load-system-needs-a-connection
  "Without a connection the request is an error."
  (with-ide (session slynk-port)
    (declare (ignorable slynk-port))
    (is (= -32002 (error-code
                   (rpc session "ide/loadSystem"
                        (make-object "system" "locutus-sys")))))))
