(defpackage :clide/tests/extension/user
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:extension-suite)
  (:import-from :clide/extension/user
                #:config-path
                #:config-directory)
  (:documentation "The user package and the config path."))

(in-package :clide/tests/extension/user)


;;; Code:

(in-suite extension-suite)

;;; Extension

(defun fake-environment (&rest pairs)
  "Return a function that looks up a variable in the plist PAIRS."
  (lambda (name)
    (getf pairs (intern name :keyword) nil)))

(test config-path-follows-the-platform
  "The config is in XDG_CONFIG_HOME, else the home directory, else
APPDATA on Windows; CLIDE_CONFIG names the file itself."
  (flet ((path (windows &rest pairs)
           (let ((found (config-path :getenv (apply #'fake-environment
                                                    pairs)
                                      :windows windows)))
             (and found (namestring found)))))
    (is (equal "/home/locutus/.config/vsclide/config.lisp"
               (path nil :home "/home/locutus")))
    (is (equal "/home/locutus/cfg/vsclide/config.lisp"
               (path nil :home "/home/locutus"
                         :xdg_config_home "/home/locutus/cfg")))
    (is (equal "C:/Users/locutus/vsclide/config.lisp"
               (path t :appdata "C:/Users/locutus")))
    (is (equal "/tmp/locutus.lisp"
               (path nil :clide_config "/tmp/locutus.lisp"
                         :home "/home/locutus")))
    (is (null (path nil)))
    (is (null (config-directory :getenv (fake-environment)
                                :windows t)))))
