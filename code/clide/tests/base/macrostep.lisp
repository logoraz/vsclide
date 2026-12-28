(defpackage :clide/tests/base/macrostep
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
  (:documentation "The macro stepper method."))

(in-package :clide/tests/base/macrostep)


;;; Code:

(in-suite base-suite)

(defun contains (needle text)
  "Return true when TEXT has NEEDLE in it, whatever the case; slynk
prints the symbols in lower case."
  (search needle text :test #'char-equal))

(defun expand-ide (session code &optional package)
  "Send ide/macroexpand for CODE and return the result object."
  (let ((params (make-object "code" code)))
    (when package
      (setf (gethash "package" params) package))
    (result (rpc session "ide/macroexpand" params))))

(test macroexpand-expands-one-level
  "A macro form is expanded once; the macros in the expansion stay."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (eval-ide session
              "(defmacro locutus-twice (x) `(locutus-once ,x ,x))")
    (eval-ide session
              "(defmacro locutus-once (a b) `(progn ,a ,b))")
    (let ((result (expand-ide session "(locutus-twice 1)")))
      (is (eq t (gethash "ok" result)))
      (is (contains "locutus-once" (gethash "expansion" result)))
      (is (not (contains "progn" (gethash "expansion" result)))))))

(test macroexpand-leaves-a-function-call
  "A form that is no macro form expands to itself."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((result (expand-ide session "(list 1 2)")))
      (is (eq t (gethash "ok" result)))
      (is (contains "list" (gethash "expansion" result))))))

(test macroexpand-reads-in-the-package
  "The form is read in the package asked for."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (eval-ide session "(defpackage :locutus-macros (:use :cl))")
    (eval-ide session
              "(defmacro locutus-macros::locutus-m (x) `(list ,x))")
    (let ((result (expand-ide session "(locutus-m 1)" "LOCUTUS-MACROS")))
      (is (eq t (gethash "ok" result)))
      (is (contains "list" (gethash "expansion" result))))))

(test macroexpand-reports-an-unreadable-form
  "A form that cannot be read is a reply with ok false."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((result (expand-ide session "(when t")))
      (is (null (gethash "ok" result)))
      (is (stringp (gethash "error" result))))))

(test macroexpand-reports-a-failing-macro
  "A macro that signals is a reply with ok false, not a debugger."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (eval-ide session
              "(defmacro locutus-fail () (error \"locutus\"))")
    (let ((result (expand-ide session "(locutus-fail)")))
      (is (null (gethash "ok" result)))
      (is (search "locutus" (gethash "error" result))))))

(test macroexpand-needs-a-connection
  "Without a connection the request is an error."
  (with-ide (session slynk-port)
    (declare (ignorable slynk-port))
    (is (= -32002 (error-code
                   (rpc session "ide/macroexpand"
                        (make-object "code" "(when t 1)")))))))
