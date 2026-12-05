(defpackage :clide/tests/extension/commands
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:extension-suite)
  (:import-from :clide/extension/commands
                #:command-description
                #:find-command
                #:list-commands
                #:run-command)
  (:import-from :clide/tests/harness/unit
                #:eval-in-user)
  (:documentation "Commands defined by the user config."))

(in-package :clide/tests/extension/commands)


;;; Code:

(in-suite extension-suite)

;;; Commands

(defvar *ran* '()
  "What the methods the tests add to a command have done.")

(test define-command-registers-a-command
  "A command is found by its lower case name, its description is the
string before the body, and the body runs with the connection."
  (eval-in-user "(define-command locutus-hello (ide)
                   \"Say hello.\"
                   (list ide \"hello\"))")
  (eval-in-user "(define-command locutus-bare () 7)")
  (let ((hello (find-command "locutus-hello"))
        (bare (find-command "locutus-bare")))
    (is (equal "Say hello." (command-description hello)))
    (is (equal '(:connection "hello") (run-command hello :connection)))
    (is (null (command-description bare)))
    (is (eql 7 (run-command bare nil)))
    (is (null (find-command "locutus-missing")))))

(test a-string-alone-is-the-value-not-the-description
  "A body of one string is what the command returns."
  (eval-in-user "(define-command locutus-text () \"just text\")")
  (let ((command (find-command "locutus-text")))
    (is (null (command-description command)))
    (is (equal "just text" (run-command command nil)))))

(test commands-are-listed-in-order-and-replaced
  "The list is in the order of the names, and defining a name again
replaces the command."
  (eval-in-user "(define-command locutus-b () 1)")
  (eval-in-user "(define-command locutus-a () 1)")
  (eval-in-user "(define-command locutus-b () 2)")
  (let ((names (loop :for command :in (list-commands)
                     :for name := (princ-to-string command)
                     :when (search "LOCUTUS-" (string-upcase name))
                       :collect (subseq name (1+ (position #\Space name))
                                        (1- (length name))))))
    (is (equal '("locutus-a" "locutus-b")
               (remove-if-not (lambda (name)
                                (member name '("locutus-a" "locutus-b")
                                        :test #'string=))
                              names))))
  (is (eql 2 (run-command (find-command "locutus-b") nil))))

(test a-command-takes-methods
  "A user can write methods on RUN-COMMAND for a command."
  (setf *ran* '())
  (eval-in-user "(define-command locutus-wrapped () 7)")
  (eval-in-user "(defmethod run-command :after
                     ((command locutus-wrapped) ide)
                   (declare (ignore ide))
                   (push :after clide/tests/extension/commands::*ran*))")
  (is (eql 7 (run-command (find-command "locutus-wrapped") nil)))
  (is (equal '(:after) *ran*)))
