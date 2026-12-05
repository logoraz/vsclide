(defpackage :clide/tests/extension/indentation
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:extension-suite)
  (:import-from :clide/extension/indentation
                #:find-indentation
                #:list-indentations
                #:register-indentation
                #:register-user-indentation-methods)
  (:import-from :usocket
                #:socket-close)
  (:import-from :clide/base/server
                #:make-server
                #:start-server
                #:stop-server)
  (:import-from :clide/ide
                #:register-ide-methods)
  (:import-from :clide/tests/harness/unit
                #:eval-in-user)
  (:import-from :clide/tests/harness/server
                #:token
                #:connect
                #:call
                #:initialize
                #:define-in-user)
  (:documentation "Indentation rules of the user config."))

(in-package :clide/tests/extension/indentation)


;;; Code:

(in-suite extension-suite)

;;; Indentation

(test define-indentation-sets-a-rule-by-lower-case-name
  "The name is lower case and without a package prefix, the spec is not
evaluated, and defining a name again replaces the rule."
  (eval-in-user "(define-indentation Locutus-With (4 &body))")
  (is (equal '(4 &body) (find-indentation "locutus-with")))
  (is (equal '(4 &body) (find-indentation "cl-user:locutus-with")))
  (eval-in-user "(define-indentation locutus-with (no-such-function 1))")
  (is (equal '(clide-user::no-such-function 1)
             (find-indentation "LOCUTUS-WITH"))))

(test indentation-rules-are-listed-in-order
  "The list holds (NAME . SPEC) in the order of the names."
  (register-indentation "locutus-b" 1)
  (register-indentation "locutus-a" nil)
  (let ((mine (remove-if-not (lambda (entry)
                               (member (car entry)
                                       '("locutus-a" "locutus-b")
                                       :test #'string=))
                             (list-indentations))))
    (is (equal '(("locutus-a") ("locutus-b" . 1)) mine))))

(test an-indentation-spec-must-be-a-spec
  "A spec that is neither atoms nor a proper list of them is refused,
and refused rules are not kept."
  (signals error (register-indentation "locutus-bad" (cons 1 2)))
  (signals error (register-indentation "locutus-bad" (list (make-hash-table))))
  (is (null (find-indentation "locutus-bad"))))

;;; Indentation

(test config-indentation-lists-the-rules-of-the-user
  "config/indentation returns the rules of the config, with the spec as
JSON."
  (define-in-user "(define-indentation locutus-with (4 &body))")
  (define-in-user "(define-indentation locutus-plain nil)")
  (let* ((server (make-server :token (token)))
         (hub (register-ide-methods server)))
    (register-user-indentation-methods hub)
    (let ((port (start-server server)))
      (unwind-protect
           (multiple-value-bind (socket stream) (connect port)
             (unwind-protect
                  (progn
                    (initialize stream (token))
                    (let* ((rules (gethash
                                   "rules"
                                   (gethash "result"
                                            (call stream 2
                                                  "config/indentation"))))
                           (with (find "locutus-with" rules
                                       :key (lambda (rule)
                                              (gethash "name" rule))
                                       :test #'string=))
                           (plain (find "locutus-plain" rules
                                        :key (lambda (rule)
                                               (gethash "name" rule))
                                        :test #'string=)))
                      (is (equalp #(4 "&body") (gethash "spec" with)))
                      (is (eq 'null (gethash "spec" plain)))))
               (socket-close socket)))
        (stop-server server)))))
