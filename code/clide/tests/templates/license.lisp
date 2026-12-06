(defpackage :clide/tests/templates/license
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:templates-suite)
  (:import-from :clide/tests/harness/project
                #:with-project)
  (:import-from :clide/templates/license
                #:project-license
                #:project-author
                #:identify-license)
  (:documentation "What a project says of its license and author."))

(in-package :clide/tests/templates/license)


;;; Code:

(in-suite templates-suite)

(defparameter *mit*
  "MIT License

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software")

(test license-asd-wins
  "The :license of the .asd is used over the LICENSE file, and an SPDX
expression in it is kept whole."
  (with-project (root `(("locutus.asd"
                         . "(defsystem \"locutus\"
                              :author \"Locutus\"
                              :license \"LGPL-2.1-only WITH LLGPL\")")
                        ("LICENSE" . ,*mit*)))
    (is (equal "LGPL-2.1-only WITH LLGPL" (project-license root)))
    (is (equal "Locutus" (project-author root)))))

(test license-from-the-file
  "Without a :license the text of the LICENSE file says."
  (with-project (root `(("locutus.asd" . "(defsystem \"locutus\")")
                        ("LICENSE" . ,*mit*)))
    (is (equal "MIT" (project-license root)))
    (is (null (project-author root)))))

(test license-identify
  "The licenses that are known are told by their text, whatever its line
breaks; an SPDX line counts first."
  (is (equal "LGPL-2.1-only"
             (identify-license "GNU LESSER GENERAL PUBLIC
LICENSE
Version 2.1, February 1999")))
  (is (equal "LGPL-3.0-only"
             (identify-license "GNU Lesser General Public License
Version 3, 29 June 2007")))
  (is (equal "GPL-3.0-only"
             (identify-license "GNU General Public License
Version 3, 29 June 2007")))
  (is (equal "Apache-2.0"
             (identify-license "Apache License Version 2.0")))
  (is (equal "BSD-3-Clause"
             (identify-license "Redistribution and use in source and
binary forms, with or without modification, are permitted provided
Neither the name of the copyright holder")))
  (is (equal "MPL-2.0"
             (identify-license "SPDX-License-Identifier: MPL-2.0
anything")))
  (is (null (identify-license "All rights reserved."))))

(test license-none-and-unreadable
  "No license anywhere, or an .asd that cannot be read, is NIL and no
error."
  (with-project (root '(("locutus.asd" . "(defsystem \"locutus\")")))
    (is (null (project-license root))))
  (with-project (root '(("locutus.asd" . "(defsystem #.(boom) :license")))
    (is (null (project-license root)))
    (is (null (project-author root))))
  (with-project (root '(("locutus.asd" . "(defsystem \"locutus\"
                                             :author (\"A\" \"B\"))")))
    (is (equal "A" (project-author root)))))
