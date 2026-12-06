(defpackage :clide/templates/license
  (:use :cl)
  (:export #:system-file
           #:system-option
           #:project-license
           #:project-author
           #:identify-license)
  (:documentation "What a project says about its license and author.

The .asd file of the system is read as data, never loaded, for its
:license and :author; failing that the license is told from the text of
the LICENSE file.  Nothing here knows of an editor or of a dialect."))

(in-package :clide/templates/license)


;;; Code:

(defparameter *license-files*
  '("LICENSE" "LICENSE.md" "LICENSE.txt" "LICENCE" "COPYING"
    "COPYING.md" "COPYING.txt" "UNLICENSE")
  "The names a license file has, the first found being read.")

(defparameter *known-licenses*
  '(("AGPL-3.0-only" "gnu affero general public license" "version 3")
    ("LGPL-3.0-only" "gnu lesser general public license" "version 3")
    ("LGPL-2.1-only" "gnu lesser general public license" "version 2.1")
    ("GPL-3.0-only" "gnu general public license" "version 3")
    ("GPL-2.0-only" "gnu general public license" "version 2")
    ("Apache-2.0" "apache license" "version 2.0")
    ("MPL-2.0" "mozilla public license" "2.0")
    ("MIT" "permission is hereby granted, free of charge")
    ("ISC" "permission to use, copy, modify, and/or distribute this"
     "with or without fee")
    ("BSD-3-Clause" "redistribution and use in source and binary forms"
     "neither the name")
    ("BSD-2-Clause" "redistribution and use in source and binary forms")
    ("Unlicense" "free and unencumbered software"))
  "The SPDX identifier of a license and the phrases its text has, all of
them.  The order matters: the first that fits wins, so a license whose
text holds the phrases of another comes first.")

(defun system-file (root)
  "Return the .asd file in the directory ROOT, the first by name, or NIL
when there is none."
  (first (sort (directory (merge-pathnames "*.asd" root))
               #'string< :key #'namestring)))

(defun system-form-p (form)
  "True when FORM is a defsystem form, whatever package it is written
in."
  (and (consp form)
       (symbolp (first form))
       (string-equal (symbol-name (first form)) "DEFSYSTEM")))

(defun system-plist (file)
  "Return the options of the defsystem form in the .asd FILE, or NIL when
there is none or the file cannot be read.  The file is read, not loaded,
with the reader's evaluation off, in a package of its own."
  (when file
    (let ((scratch (make-package (symbol-name (gensym "TEMPLATES"))
                                 :use '(:cl))))
      (unwind-protect
           (handler-case
               (let ((*read-eval* nil)
                     (*package* scratch))
                 (with-open-file (in file :external-format :utf-8)
                   (loop :for form := (read in nil in)
                         :until (eq form in)
                         :when (system-form-p form)
                           :return (cddr form))))
             (error () nil))
        (delete-package scratch)))))

(defun plist-value (plist key)
  "Return what PLIST holds under KEY, a keyword, or NIL; PLIST may be
ill formed."
  (loop :for (name value) :on plist :by #'cddr
        :when (eq name key) :return value))

(defun text-of (value)
  "Return VALUE as a string: a string, or the first string of a list,
or NIL when it is neither or is empty."
  (let ((text (if (consp value) (find-if #'stringp value) value)))
    (and (stringp text) (plusp (length text)) text)))

(defun system-option (root key)
  "Return the string the defsystem in ROOT gives KEY, a keyword such as
:license, or NIL."
  (text-of (plist-value (system-plist (system-file root)) key)))


;;; The license

(defun license-text (root)
  "Return the text of the license file in ROOT, or NIL when there is
none or it cannot be read."
  (dolist (name *license-files*)
    (let ((path (probe-file (merge-pathnames name root))))
      (when (and path (pathname-name path))
        (return (handler-case
                    (uiop:read-file-string path :external-format :utf-8)
                  (error () nil)))))))

(defun spdx-line (text)
  "Return the identifier an SPDX-License-Identifier line of TEXT gives,
or NIL."
  (let ((tag "SPDX-License-Identifier:"))
    (let ((at (search tag text)))
      (when at
        (let* ((start (+ at (length tag)))
               (end (or (position #\Newline text :start start)
                        (length text)))
               (id (string-trim '(#\Space #\Tab #\Return)
                                (subseq text start end))))
          (and (plusp (length id)) id))))))

(defun identify-license (text)
  "Return the SPDX identifier of the license TEXT is of, or NIL when it
is none that is known.  An SPDX-License-Identifier line in it counts
first."
  (or (spdx-line text)
      (let ((plain (cl-ppcre:regex-replace-all
                    "\\s+" (string-downcase text) " ")))
        (first (find-if (lambda (entry)
                          (every (lambda (phrase) (search phrase plain))
                                 (rest entry)))
                        *known-licenses*)))))

(defun project-license (root)
  "Return the SPDX identifier or expression of the license of the
project at ROOT: the :license of its .asd, else what its LICENSE file
is of; NIL when neither says."
  (or (system-option root :license)
      (let ((text (license-text root)))
        (and text (identify-license text)))))

(defun project-author (root)
  "Return the :author of the .asd at ROOT, or NIL."
  (system-option root :author))
