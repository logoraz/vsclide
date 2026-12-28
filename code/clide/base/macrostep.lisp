(defpackage :clide/base/macrostep
  (:use :cl)
  (:import-from :clide/base/jsonrpc
                #:make-object
                #:raise)
  (:import-from :clide/base/slynk-wire
                #:sym)
  (:import-from :clide/base/slynk-client
                #:slynk-error
                #:client-call)
  (:import-from :clide/base/hub
                #:require-client
                #:register-ide-method
                #:required-string
                #:optional-string
                #:json-value
                #:+slynk-failure+)
  (:export #:register-macrostep-methods)
  (:documentation "Macro expansion in a live image, for the ide methods."))

(in-package :clide/base/macrostep)


;;; Code:
;;;
;;; The macro stepper expands a form one level at a time, so the
;;; expansion is wanted from the image that knows the macros, in the
;;; package the form is read in.  Request:
;;;
;;;   ide/macroexpand {code, package?}
;;;       expand the form read from the string CODE once, as
;;;       macroexpand-1 does, and reply {ok, expansion, error}
;;;
;;; The expansion is printed as slynk prints one, pretty and with the
;;; symbols as the package asks.  A form that is no macro form expands
;;; to itself.  A form that cannot be read, or a macro that signals,
;;; is a reply with ok false and the message in error; it is not a
;;; failure, and no debugger is entered.  Placing the result in the
;;; text is the editor's work.

(defun macroexpand-form (code)
  "Return the wire form that expands the string CODE once in slynk.
Errors are caught on the server, so no debugger is entered; the form
returns (:error TEXT) after one, else (:ok EXPANSION-TEXT)."
  (list (sym "cl:handler-case")
        (list (sym "cl:list") :ok
              (list (sym "slynk:slynk-macroexpand-1") code))
        (list (sym "cl:serious-condition")
              (list (sym "c"))
              (list (sym "cl:list") :error
                    (list (sym "cl:princ-to-string") (sym "c"))))))

(defun expansion-object (result)
  "Return the JSON object for RESULT, what MACROEXPAND-FORM's form
returned."
  (if (and (consp result) (eq (first result) :ok))
      (make-object "ok" t
                   "expansion" (json-value (second result))
                   "error" 'null)
      (make-object "ok" nil
                   "expansion" 'null
                   "error" (json-value (second result)))))

(defun expand-code (ide params)
  "Handle ide/macroexpand: expand the form in the string code once."
  (let ((code (required-string params "code"))
        (package (optional-string params "package"))
        (client (require-client ide)))
    (handler-case
        (expansion-object
         (client-call client (macroexpand-form code)
                      :package package :timeout nil))
      (slynk-error (condition)
        (raise +slynk-failure+ (princ-to-string condition))))))


;;; Registration

(defun register-macrostep-methods (hub)
  "Register the macro stepper methods on HUB, a value of
REGISTER-IDE-METHODS."
  (register-ide-method hub "ide/macroexpand" #'expand-code)
  hub)
