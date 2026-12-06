(defpackage :clide/extension/template-commands
  (:use :cl)
  (:import-from :clide/extension/commands
                #:command
                #:run-command
                #:register-command)
  (:import-from :clide/extension/vscode
                #:editor-file
                #:insert-text)
  (:import-from :clide/templates/context
                #:file-context)
  (:import-from :clide/templates/template
                #:template-name
                #:template-description
                #:list-templates
                #:expand-template
                #:*registrar*)
  (:export #:template-command
           #:template-command-template
           #:command-name-of)
  (:documentation "Templates as commands: each template is in the
\"VSCLIDE: Run Command\" picker as template-NAME, and running it inserts
the text of the template at the cursor of the active editor."))

(in-package :clide/extension/template-commands)


;;; Code:

(defclass template-command (command)
  ((template :initarg :template :reader template-command-template))
  (:documentation "A command that inserts the text of the template
called TEMPLATE, a name; the template is looked up when it runs, so one
the user has replaced is the one that is used."))

(defun command-name-of (template)
  "Return the name of the command of TEMPLATE."
  (concatenate 'string "template-" (template-name template)))

(defmethod run-command ((command template-command) ide)
  "Insert the text of the template of COMMAND, made for the file of the
active editor."
  (declare (ignore ide))
  (let ((file (or (editor-file)
                  (error "Open a saved file first."))))
    (insert-text (expand-template (template-command-template command)
                                  (file-context file)))
    nil))

(defun register-template-command (template)
  "Make TEMPLATE a command, in place of the one it had."
  (register-command
   (make-instance 'template-command
                  :name (command-name-of template)
                  :description (template-description template)
                  :template (template-name template))))

(setf *registrar* #'register-template-command)
(mapc #'register-template-command (list-templates))
