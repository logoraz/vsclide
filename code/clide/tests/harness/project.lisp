(defpackage :clide/tests/harness/project
  (:use :cl)
  (:export #:call-with-project
           #:with-project)
  (:documentation "A project on the disk for a test: a directory with
the files a test names, which is gone when the test is done."))

(in-package :clide/tests/harness/project)


;;; Code:

(defun call-with-project (files function)
  "Make a directory holding FILES, a list of (path . text) with the path
relative to it, call FUNCTION with its pathname, and delete it after."
  (let ((root (uiop:ensure-directory-pathname
               (merge-pathnames
                (format nil "clide-test-~36r/" (random (expt 36 8)))
                (uiop:temporary-directory)))))
    (unwind-protect
         (progn
           (dolist (entry files)
             (let ((path (merge-pathnames (car entry) root)))
               (ensure-directories-exist path)
               (with-open-file (out path :direction :output
                                         :if-exists :supersede
                                         :external-format :utf-8)
                 (write-string (cdr entry) out))))
           (ensure-directories-exist root)
           (funcall function (truename root)))
      (uiop:delete-directory-tree root :validate t
                                       :if-does-not-exist :ignore))))

(defmacro with-project ((root files) &body body)
  "Run BODY with ROOT bound to the pathname of a directory holding
FILES, a list of (path . text) forms evaluated."
  `(call-with-project ,files (lambda (,root) ,@body)))
