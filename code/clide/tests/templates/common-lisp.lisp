(defpackage :clide/tests/templates/common-lisp
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:templates-suite)
  (:import-from :clide/templates/context
                #:make-context)
  (:import-from :clide/templates/template
                #:define-template
                #:expand-template
                #:find-template
                #:register-template
                #:template-unavailable)
  (:import-from :clide/templates/common-lisp)
  (:documentation "The templates of Common Lisp."))

(in-package :clide/tests/templates/common-lisp)


;;; Code:

(in-suite templates-suite)

(defun context (&rest keys)
  "Return a context of a file in a system, with KEYS over the defaults."
  (apply #'make-context
         (append keys
                 '(:file "/tmp/locutus/code/base/core.lisp"
                   :root "/tmp/locutus/"
                   :system "locutus"
                   :package-name "locutus/base/core"
                   :license "MIT"
                   :author "Locutus"
                   :year 2026))))

(defparameter *keyword-package*
  "(defpackage :locutus/base/core
  (:use :cl)
  (:export)
  (:documentation \"TODO\"))

(in-package :locutus/base/core)


;;; Code:
")

(defparameter *uninterned-package*
  "(defpackage #:locutus/base/core
  (:use #:cl)
  (:export)
  (:documentation \"TODO\"))

(in-package #:locutus/base/core)


;;; Code:
")

(defparameter *header*
  ";;;; SPDX-License-Identifier: MIT
;;;; Copyright (C) 2026 Locutus
;;;;
;;;; Licensed under the MIT; see the LICENSE file in this repository.
")

(test templates-packages
  "A package comes with keyword names, or with uninterned ones."
  (is (equal *keyword-package*
             (expand-template 'keyword-package (context))))
  (is (equal *uninterned-package*
             (expand-template 'uninterned-package (context)))))

(test templates-header
  "The header follows the license of the project, and has no copyright
line without an author."
  (is (equal *header* (expand-template 'spdx-preamble (context))))
  (is (equal ";;;; SPDX-License-Identifier: MIT
;;;;
;;;; Licensed under the MIT; see the LICENSE file in this repository.
"
             (expand-template 'spdx-preamble (context :author nil))))
  (signals template-unavailable
    (expand-template 'spdx-preamble (context :license nil))))

(test templates-combined
  "The header and the package are one template, with a blank line
between."
  (is (equal (concatenate 'string *header* (string #\Newline)
                          *keyword-package*)
             (expand-template 'package-with-spdx (context)))))

(test templates-not-available
  "Without a system there is no package; without a file, no system."
  (signals template-unavailable
    (expand-template 'keyword-package (context :package-name nil)))
  (signals template-unavailable
    (expand-template 'defsystem (make-context))))

(test templates-defsystem
  "A defsystem is named for the .asd file, or else the system."
  (is (equal "(defsystem \"yogi\"
  :description \"TODO\"
  :author \"Locutus\"
  :license \"MIT\"
  :version \"0.1.0\"
  :depends-on ()
  :components ((:file \"yogi\")))
"
             (expand-template 'defsystem
                              (context :file "/tmp/locutus/yogi.asd"))))
  (is (search "(defsystem \"locutus\""
              (expand-template 'defsystem (context))))
  (is (null (search ":author"
                    (expand-template 'defsystem
                                     (context :author nil))))))

(test templates-replaced
  "A template the user defines again replaces the one there was, and the
templates made of it follow."
  (let ((original (find-template 'keyword-package)))
    (unwind-protect
         (progn
           (define-template keyword-package (context)
             "Mine."
             "mine")
           (is (equal "mine" (expand-template 'keyword-package (context))))
           (is (search "mine" (expand-template 'package-with-spdx
                                               (context)))))
      (register-template original))
    (is (equal *keyword-package*
               (expand-template 'keyword-package (context))))))
