(defpackage :clide/startup
  (:use :cl)
  (:import-from :clide/extension/user
                #:config-path)
  (:import-from :clide/extension/config
                #:reload-config
                #:state-exists
                #:state-problems
                #:problem-message
                #:problem-line)
  (:export #:start-config)
  (:documentation "What clide does before it serves anything."))

(in-package :clide/startup)


;;; Code:

(defun start-config (log-fn)
  "Load the user's config file, and return its path, or NIL when there
is no place to look.  Each problem is passed to LOG-FN as a format
control and its arguments.  Nothing the config does stops clide."
  (let* ((path (config-path))
         (state (reload-config path)))
    (when (state-exists state)
      (dolist (problem (state-problems state))
        (funcall log-fn "config.lisp line ~d: ~a"
                 (problem-line problem) (problem-message problem))))
    path))
