(defpackage :clide/tests/extension/template-commands
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:extension-suite)
  (:import-from :clide/tests/harness/project
                #:with-project)
  (:import-from :clide/extension/commands
                #:find-command
                #:list-commands
                #:command-name
                #:command-description
                #:run-command)
  (:import-from :clide/extension/vscode
                #:*requester*)
  (:import-from :clide/templates/template
                #:define-template)
  (:import-from :clide/extension/template-commands)
  (:documentation "Templates as commands."))

(in-package :clide/tests/extension/template-commands)


;;; Code:

(in-suite extension-suite)

(test template-commands-listed
  "Each template is a command named template-NAME, with its text."
  (let ((names (mapcar #'command-name (list-commands))))
    (dolist (name '("template-keyword-package"
                    "template-uninterned-package"
                    "template-spdx-preamble"
                    "template-package-with-spdx"
                    "template-defsystem"))
      (is (member name names :test #'string=) "~a" name)))
  (is (stringp (command-description
                (find-command "template-keyword-package")))))

(defun run-in (file name)
  "Run the command NAME with an editor on FILE, a string or NIL, and
return the text it inserted, or NIL."
  (let* ((inserted nil)
         (*requester*
           (lambda (method params timeout)
             (declare (ignore timeout))
             (cond ((string= method "editor/state")
                    (or file 'null))
                   ((string= method "editor/insert")
                    (setf inserted (gethash "text" params))
                    'null)
                   (t 'null)))))
    (run-command (find-command name) nil)
    inserted))

(test template-commands-insert
  "Running the command inserts the text for the file of the editor."
  (with-project (root '(("locutus.asd" . "(defsystem \"locutus\")")
                        ("code/core.lisp" . "")))
    (let ((file (namestring (merge-pathnames "code/core.lisp" root))))
      (is (search "(defpackage :locutus/core"
                  (run-in file "template-keyword-package")))
      (is (search "(defpackage #:locutus/core"
                  (run-in file "template-uninterned-package"))))))

(test template-commands-errors
  "With no saved file open, the command fails with a message."
  (signals error (run-in nil "template-keyword-package")))

(test template-commands-new-template
  "A template defined later is a command at once."
  (define-template locutus-note (context)
    "A note."
    "note")
  (is (find-command "template-locutus-note")))
