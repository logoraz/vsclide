(defpackage :clide/templates/template
  (:use :cl)
  (:import-from :bordeaux-threads-2
                #:make-lock
                #:with-lock-held)
  (:export #:template
           #:make-template
           #:template-name
           #:template-description
           #:template-function
           #:define-template
           #:register-template
           #:find-template
           #:list-templates
           #:expand-template
           #:template-unavailable
           #:unavailable
           #:*registrar*)
  (:documentation "Templates: text for a new file, made from where the
file is.

A template is a function of a context (clide/templates/context) that
returns a string.  DEFINE-TEMPLATE writes one, so it reads like a
function, and a template that is there is replaced by one of its name.
A template can ask another for its text with EXPAND-TEMPLATE, so that
one made of the others follows what the user changes."))

(in-package :clide/templates/template)


;;; Code:

(defstruct template
  "A NAME, which is lower case and unique, a DESCRIPTION, a line of text
or NIL, and the FUNCTION of a context that returns the text."
  name description function)

(define-condition template-unavailable (error)
  ((reason :initarg :reason :reader template-unavailable-reason))
  (:report (lambda (condition stream)
             (write-string (template-unavailable-reason condition)
                           stream)))
  (:documentation "A template cannot be made here, for the REASON a user
can act on."))

(defun unavailable (reason)
  "Signal that the template cannot be made, for REASON, a string."
  (error 'template-unavailable :reason reason))

(defvar *templates* (make-hash-table :test 'equal)
  "The templates known, by name.")

(defvar *lock* (make-lock :name "clide-templates")
  "Held while *TEMPLATES* is read or changed.")

(defvar *registrar* nil
  "A function of a template, called when one is registered, or NIL.  The
extension sets it to make each template a command.")

(defun register-template (template)
  "Make TEMPLATE known under its name, in place of any with that name,
tell *REGISTRAR* of it, and return it."
  (with-lock-held (*lock*)
    (setf (gethash (template-name template) *templates*) template))
  (when *registrar*
    (funcall *registrar* template))
  template)

(defun normalize (name)
  "Return NAME, a string or a symbol, as the lower case string that
names a template."
  (string-downcase (string name)))

(defun find-template (name)
  "Return the template called NAME, a string or a symbol, or NIL."
  (with-lock-held (*lock*)
    (values (gethash (normalize name) *templates*))))

(defun list-templates ()
  "Return the templates known, in the order of their names."
  (with-lock-held (*lock*)
    (sort (loop :for template :being :the :hash-values :of *templates*
                :collect template)
          #'string< :key #'template-name)))

(defun expand-template (name context)
  "Return the text of the template NAME, a string or a symbol, for
CONTEXT.  Signal TEMPLATE-UNAVAILABLE when it cannot be made here, and
an error when there is none of that name."
  (let ((template (or (find-template name)
                      (error "No template ~a." (normalize name)))))
    (let ((text (funcall (template-function template) context)))
      (unless (stringp text)
        (error "The template ~a gave ~s, not a string."
               (template-name template) text))
      text)))

(defmacro define-template (name (variable) &body body)
  "Define the template NAME, whose text is what BODY returns with
VARIABLE bound to the context, a string.  The first form of BODY, a
string with more forms after it, is the description.  Call
UNAVAILABLE when the template cannot be made."
  (check-type name symbol)
  (check-type variable symbol)
  (let ((description (and (stringp (first body)) (rest body)
                          (first body)))
        (forms (if (and (stringp (first body)) (rest body))
                   (rest body)
                   body)))
    `(register-template
      (make-template :name ,(normalize name)
                     :description ,description
                     :function (lambda (,variable)
                                 (declare (ignorable ,variable))
                                 ,@forms)))))
