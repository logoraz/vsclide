(defpackage :clide/tests/sexp/forms
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:sexp-suite)
  (:import-from :clide/sexp/forms
                #:make-forms-table
                #:add-forms
                #:lookup-form
                #:make-form
                #:form-role
                #:form-kind
                #:form-shape)
  (:documentation "The table of forms of a dialect."))

(in-package :clide/tests/sexp/forms)


;;; Code:

(in-suite sexp-suite)

(test forms-lookup
  "A name is found in any case, and an unknown one is not."
  (let ((table (make-forms-table)))
    (add-forms table :special '("Foo" "bar"))
    (is (eq :special (form-role (lookup-form table "FOO"))))
    (is (eq :special (form-role (lookup-form table "bar"))))
    (is (null (lookup-form table "baz")))))

(test forms-replace
  "A later definition of a name replaces an earlier one."
  (let ((table (make-forms-table)))
    (add-forms table :special '("foo"))
    (add-forms table :definer '("foo") :kind :function :shape :code)
    (is (eq :definer (form-role (lookup-form table "foo"))))
    (is (eq :function (form-kind (lookup-form table "foo"))))
    (is (eq :code (form-shape (lookup-form table "foo"))))))

(test forms-strip-and-fallback
  "The strip function takes off a prefix, and the fallback answers for a
name the table lacks."
  (let ((table (make-forms-table
                :strip (lambda (name)
                         (subseq name (1+ (or (position #\/ name
                                                        :from-end t)
                                              -1))))
                :fallback (lambda (lower)
                            (and (string= lower "dyn")
                                 (make-form :special nil nil))))))
    (add-forms table :definer '("def") :kind :function :shape :code)
    (is (eq :function (form-kind (lookup-form table "pkg/def"))))
    (is (eq :special (form-role (lookup-form table "dyn"))))
    (is (null (lookup-form table "other")))))
