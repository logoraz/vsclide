(defpackage :clide/tests/suite
  (:use :cl :5am)
  (:export #:suite
           #:base-suite
           #:sexp-suite
           #:reader-suite
           #:scheme-suite
           #:elisp-suite
           #:templates-suite
           #:extension-suite
           #:interface-suite)
  (:documentation "Root suite for all unit tests, and one for each part of
clide."))

(in-package :clide/tests/suite)


;;; Code:

(def-suite suite
  :description "All unit tests.")

(def-suite base-suite
  :description "Tests for the core of clide."
  :in suite)

(def-suite sexp-suite
  :description "Tests for the sexp arm."
  :in suite)

(def-suite reader-suite
  :description "Tests for the reader arm."
  :in suite)

(def-suite scheme-suite
  :description "Tests for the Scheme arm."
  :in suite)

(def-suite elisp-suite
  :description "Tests for the Emacs Lisp arm."
  :in suite)

(def-suite templates-suite
  :description "Tests for the templates arm."
  :in suite)

(def-suite extension-suite
  :description "Tests for the extension arm."
  :in suite)

(def-suite interface-suite
  :description "Tests for the top level: ide methods, REPLs and events."
  :in suite)
