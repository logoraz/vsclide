(defpackage :clide/templates/common-lisp
  (:use :cl)
  (:import-from :clide/templates/context
                #:context-file
                #:context-system
                #:context-package-name
                #:context-license
                #:context-author
                #:context-year)
  (:import-from :clide/templates/template
                #:define-template
                #:expand-template
                #:unavailable)
  (:documentation "The templates of Common Lisp: a package, a license
header, the two together and a system.  Other dialects write theirs
in files of their own."))

(in-package :clide/templates/common-lisp)


;;; Code:

(defun package-skeleton (name sigil)
  "Return a defpackage and in-package skeleton for the package NAME,
whose symbols are written with SIGIL, \":\" or \"#:\".  It ends with a
;;; Code: marker two blank lines below the in-package form."
  (format nil "(defpackage ~a~a~%  (:use ~acl)~%  (:export)~%  ~
               (:documentation \"TODO\"))~%~%(in-package ~a~a)~%~%~%~
               ;;; Code:~%"
          sigil name sigil sigil name))

(defun package-name-of (context)
  "Return the package name CONTEXT gives, or say there is none."
  (or (context-package-name context)
      (unavailable "No system found: open a file below an .asd.")))

(defun license-header (context)
  "Return the license header of CONTEXT as comments, or say there is no
license to read.  The copyright line is left out when no author is
known."
  (let ((license (or (context-license context)
                     (unavailable
                      "No license: set :license in the .asd or add LICENSE.")))
        (author (context-author context)))
    (with-output-to-string (out)
      (format out ";;;; SPDX-License-Identifier: ~a~%" license)
      (when author
        (format out ";;;; Copyright (C) ~d ~a~%" (context-year context)
                author))
      (format out ";;;;~%")
      (format out ";;;; Licensed under the ~a; see the LICENSE file in ~
                   this repository.~%"
              license))))

(defun system-name-of (context)
  "Return the name of the system a file of CONTEXT is, or is in: the
name of an .asd file, else of the system it is in, else the name of its
directory."
  (let ((file (or (context-file context)
                  (unavailable "Save the file first."))))
    (cond ((equal "asd" (pathname-type file)) (pathname-name file))
          ((context-system context))
          (t (let ((directory (first (last (pathname-directory file)))))
               (if (stringp directory)
                   directory
                   (unavailable "No name for the system.")))))))

(define-template keyword-package (context)
  "A defpackage and in-package, with keyword names."
  (package-skeleton (package-name-of context) ":"))

(define-template uninterned-package (context)
  "A defpackage and in-package, with uninterned names."
  (package-skeleton (package-name-of context) "#:"))

(define-template spdx-preamble (context)
  "The license header, from the license of the project."
  (license-header context))

(define-template package-with-spdx (context)
  "The license header, then a package with keyword names."
  (format nil "~a~%~a"
          (expand-template 'spdx-preamble context)
          (expand-template 'keyword-package context)))

(define-template defsystem (context)
  "A defsystem form, with the license and author of the project."
  (let ((name (system-name-of context)))
    (with-output-to-string (out)
      (format out "(defsystem ~s~%  :description \"TODO\"~%" name)
      (when (context-author context)
        (format out "  :author ~s~%" (context-author context)))
      (when (context-license context)
        (format out "  :license ~s~%" (context-license context)))
      (format out "  :version \"0.1.0\"~%  :depends-on ()~%")
      (format out "  :components ((:file ~s)))~%" name))))
