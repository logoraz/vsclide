(defpackage :clide/base/system
  (:use :cl)
  (:import-from :clide/base/jsonrpc
                #:make-object
                #:raise)
  (:import-from :clide/base/slynk-wire
                #:sym)
  (:import-from :clide/base/slynk-client
                #:slynk-error
                #:client-call-status)
  (:import-from :clide/base/hub
                #:require-client
                #:register-ide-method
                #:required-string
                #:optional-string
                #:json-value
                #:+slynk-failure+)
  (:export #:register-system-methods)
  (:documentation "Loading ASDF systems in a live image."))

(in-package :clide/base/system)


;;; Code:
;;;
;;; A system is loaded by ASDF in the image, which finds and builds what
;;; it depends on; how it finds a dependency is the image's business, as
;;; with ocicl, which hooks into ASDF there.  Request:
;;;
;;;   ide/loadSystem {system, file?}
;;;       load the ASDF system named SYSTEM, after loading the system
;;;       definition file FILE when there is one, and reply
;;;       {ok, aborted}
;;;
;;; An error while loading enters the debugger, as with ide/eval, and
;;; the reply comes when it is left; aborted is true then, and ok is
;;; false.  A system that ASDF does not know is such an error.

(defun load-system-form (system file)
  "Return the wire form that loads the system named SYSTEM, after the
system definition file FILE if that is a string."
  (let ((load (list (sym "asdf:load-system") system)))
    (if file
        (list (sym "cl:progn")
              (list (sym "asdf:load-asd")
                    (list (sym "uiop:parse-native-namestring") file))
              load)
        load)))

(defun load-system (ide params)
  "Handle ide/loadSystem: load an ASDF system."
  (let ((system (required-string params "system"))
        (file (optional-string params "file"))
        (client (require-client ide)))
    (handler-case
        (multiple-value-bind (status value)
            (client-call-status client (load-system-form system file)
                                :package "COMMON-LISP-USER" :timeout nil)
          (case status
            (:ok (make-object "ok" t "aborted" nil))
            (:abort (make-object "ok" nil "aborted" t))
            (t (raise +slynk-failure+ (format nil "~a" (json-value value))))))
      (slynk-error (condition)
        (raise +slynk-failure+ (princ-to-string condition))))))


;;; Registration

(defun register-system-methods (hub)
  "Register the system methods on HUB, a value of REGISTER-IDE-METHODS."
  (register-ide-method hub "ide/loadSystem" #'load-system)
  hub)
