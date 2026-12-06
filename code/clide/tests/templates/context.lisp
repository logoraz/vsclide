(defpackage :clide/tests/templates/context
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:templates-suite)
  (:import-from :clide/tests/harness/project
                #:with-project)
  (:import-from :clide/templates/context
                #:file-context
                #:context-system
                #:context-package-name
                #:context-license
                #:context-author
                #:context-root)
  (:documentation "The context of a file."))

(in-package :clide/tests/templates/context)


;;; Code:

(in-suite templates-suite)

(defun in (root path)
  "Return the full path of PATH in ROOT, as a string."
  (namestring (merge-pathnames path root)))

(defparameter *files*
  '(("locutus.asd" . "(defsystem \"locutus\" :author \"Locutus\"
                        :license \"MIT\")")
    ("code/base/core.lisp" . "")
    ("code/main.lisp" . "")
    ("tools/util.lisp" . "")))

(test context-package-names
  "The name of a package is the system, the directories and the file,
without the directories that stand for the source."
  (with-project (root *files*)
    (flet ((name (path)
             (context-package-name (file-context (in root path)))))
      (is (equal "locutus/base/core" (name "code/base/core.lisp")))
      (is (equal "locutus/main" (name "code/main.lisp")))
      (is (equal "locutus/tools/util" (name "tools/util.lisp"))))))

(test context-reads-the-project
  "The system, license and author come from the .asd above the file."
  (with-project (root *files*)
    (let ((context (file-context (in root "code/main.lisp"))))
      (is (equal "locutus" (context-system context)))
      (is (equal "MIT" (context-license context)))
      (is (equal "Locutus" (context-author context))))))

(test context-outside-a-system
  "A file with no .asd above it, and no file, give a context that knows
nothing of a system."
  (with-project (root '(("loose/a.lisp" . "")))
    (let ((context (file-context (in root "loose/a.lisp"))))
      (is (null (context-package-name context)))
      (is (null (context-license context)))))
  (is (null (context-root (file-context nil)))))
