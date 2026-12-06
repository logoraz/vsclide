(defpackage :clide/templates/context
  (:use :cl)
  (:import-from :clide/templates/license
                #:project-license
                #:project-author)
  (:export #:context
           #:make-context
           #:context-file
           #:context-root
           #:context-system
           #:context-package-name
           #:context-license
           #:context-author
           #:context-year
           #:file-context
           #:find-system-root
           #:file-package-name
           #:*ignored-directories*)
  (:documentation "What a template knows of where it is inserted: the
file, the system it is in, the name its package would have, and what
the project says of its license and author."))

(in-package :clide/templates/context)


;;; Code:

(defparameter *ignored-directories* '("code" "src")
  "Directory names left out of derived package names, for modules whose
ASDF :pathname points into them.")

(defstruct (context (:constructor make-context
                        (&key file root system package-name license
                           author (year (current-year)))))
  "Where a template is inserted.  FILE is the path of the file, ROOT the
directory of its system, SYSTEM the name of that system and PACKAGE-NAME
the name a package of the file has; each is NIL when it is not known.
LICENSE and AUTHOR are strings or NIL, and YEAR an integer."
  file root system package-name license author year)

(defun current-year ()
  "Return the year it is."
  (nth-value 5 (get-decoded-time)))

(defun find-system-root (file)
  "Return the directory nearest above FILE, FILE's own included, that
holds an .asd file, and the name of that file, as two values; NIL when
there is none."
  (loop :for dir := (uiop:pathname-directory-pathname file)
          :then (uiop:pathname-parent-directory-pathname dir)
        :for asd := (first (sort (directory (merge-pathnames "*.asd" dir))
                                 #'string< :key #'namestring))
        :when asd :return (values dir (pathname-name asd))
        :until (equal (pathname-directory dir) '(:absolute))))

(defun file-package-name (file root system)
  "Return the package name for FILE in the system SYSTEM at ROOT, as
SYSTEM/DIRECTORY/MODULE in lower case."
  (let* ((relative (uiop:enough-pathname file root))
         (directories (remove-if (lambda (name)
                                   (member name *ignored-directories*
                                           :test #'string=))
                                 (rest (pathname-directory relative)))))
    (string-downcase
     (format nil "~{~a/~}~a" (cons system directories)
             (pathname-name relative)))))

(defun file-context (file)
  "Return the context of FILE, a path or NIL, read from the disk."
  (if (null file)
      (make-context)
      (multiple-value-bind (root system) (find-system-root file)
        (make-context :file file
                      :root root
                      :system system
                      :package-name (and root
                                         (file-package-name
                                          (pathname file) root system))
                      :license (and root (project-license root))
                      :author (and root (project-author root))))))
