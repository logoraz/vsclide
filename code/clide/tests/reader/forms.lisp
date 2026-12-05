(defpackage :clide/tests/reader/forms
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:reader-suite)
  (:import-from :clide/reader/forms
                #:find-form
                #:define-forms
                #:form-role
                #:form-kind
                #:form-shape
                #:form-code-keys
                #:form-lambda-keys
                #:form-slot-keys)
  (:import-from :clide/tests/harness/unit
                #:typed)
  (:documentation "The table of forms."))

(in-package :clide/tests/reader/forms)


;;; Code:

(in-suite reader-suite)

;;; Forms

(test forms-table
  "The table says what a form does, by name, with or without a package."
  (is (eq :definer (form-role (find-form "defun"))))
  (is (eq :function (form-kind (find-form "CL:DEFUN"))))
  (is (eq :recursive (form-shape (find-form "labels"))))
  (is (eq :type (form-kind (find-form "asdf:defsystem"))))
  (is (eq :class (form-shape (find-form "define-condition"))))
  (is (equal '(":initform" ":report" ":default-initargs")
             (form-code-keys (find-form "defclass"))))
  (is (equal '(":constructor")
             (form-lambda-keys (find-form "defstruct"))))
  (is (equal '(":include") (form-slot-keys (find-form "defstruct"))))
  (is (eq :definer (form-role (find-form "define-anything"))))
  (is (null (find-form "frobnicate"))))

(test forms-can-be-added
  "A form the table did not know is known once it is defined."
  (let ((name (format nil "locutus-~a" (random 1000000))))
    (is (null (find-form name)))
    (define-forms :binder (list name) :shape :let)
    (is (eq :let (form-shape (find-form name))))
    (is (equal (list (cons "special" name) '("localVariable" . "x")
                     '("localVariable" . "x"))
               (typed (format nil "(~a ((x y)) x)" name))))))
